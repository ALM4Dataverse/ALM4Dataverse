function Get-SetupComponentSolutionName {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Solution)

    foreach ($propertyName in @('name', 'UniqueName', 'uniquename', 'FriendlyName', 'friendlyname')) {
        $value = [string](Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName $propertyName)
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            return $value
        }
    }

    if ($Solution -is [string] -and -not [string]::IsNullOrWhiteSpace($Solution)) {
        return $Solution
    }

    return ''
}

function Get-SetupComponentSolutionId {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Solution)

    foreach ($propertyName in @('solutionid', 'SolutionId', 'solutionId')) {
        $value = [string](Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName $propertyName)
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            return $value.Trim('{}')
        }
    }

    return ''
}

function ConvertTo-SetupSolutionConfigEntry {
    <#
    .SYNOPSIS
        Converts selected Dataverse solution records into editable config entries.
    .DESCRIPTION
        Keeps existing mappings, Code App and Code Site paths and custom solution settings when a
        solution selection is refreshed. Dataverse discovery metadata is retained in
        the returned object only and is ignored by the config writer.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$SelectedSolutions = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$ExistingSolutions = @()
    )

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($selectedSolution in @($SelectedSolutions)) {
        $solutionName = Get-SetupComponentSolutionName -Solution $selectedSolution
        if ([string]::IsNullOrWhiteSpace($solutionName)) {
            continue
        }

        $existing = @($ExistingSolutions | Where-Object {
                (Get-SetupComponentSolutionName -Solution $_) -ieq $solutionName
            } | Select-Object -First 1)
        $entry = if ($existing.Count -gt 0) {
            Copy-SetupDataValue -Value $existing[0]
        }
        else {
            @{}
        }

        $entry['name'] = $solutionName
        if (-not $entry.ContainsKey('deployUnmanaged')) {
            $entry['deployUnmanaged'] = $false
        }
        $solutionId = Get-SetupComponentSolutionId -Solution $selectedSolution
        if (-not [string]::IsNullOrWhiteSpace($solutionId)) {
            $entry['_solutionId'] = $solutionId
        }
        $friendlyName = [string](Get-OptionalObjectPropertyValue -InputObject $selectedSolution -PropertyName 'friendlyname')
        if ([string]::IsNullOrWhiteSpace($friendlyName)) {
            $friendlyName = [string](Get-OptionalObjectPropertyValue -InputObject $selectedSolution -PropertyName 'FriendlyName')
        }
        if (-not [string]::IsNullOrWhiteSpace($friendlyName)) {
            $entry['_friendlyName'] = $friendlyName
        }
        $entries.Add($entry)
    }

    return @($entries.ToArray())
}

function Get-SetupCodeSiteRecord {
    <#
    .SYNOPSIS
        Lists the Power Pages code sites (single-page-application sites) in an environment.
    .DESCRIPTION
        Code sites exist only in the enhanced data model, so they are rows of the
        powerpagesite table whose powerpagesitetype is 2 (0 is a default template
        site). Querying the table once and matching solution components by id avoids
        hard-coding the solutioncomponent type number, which Microsoft does not publish
        for this table. An environment without the table returns an empty result.
    .OUTPUTS
        A hashtable keyed by lower-case site id whose values hold Id and Name.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)]$Connection)

    $sites = @{}
    try {
        $rows = @(Get-DataverseRecord -Connection $Connection -TableName 'powerpagesite' -Columns @('powerpagesiteid', 'name', 'powerpagesitetype'))
    }
    catch {
        Write-Verbose "Power Pages sites are unavailable in this environment: $($_.Exception.Message)"
        return $sites
    }
    foreach ($row in $rows) {
        if ([int](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'powerpagesitetype') -ne 2) { continue }
        $siteId = ([string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'powerpagesiteid')).ToLowerInvariant()
        $siteName = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'name')
        if ([string]::IsNullOrWhiteSpace($siteId) -or [string]::IsNullOrWhiteSpace($siteName)) { continue }
        $sites[$siteId] = [pscustomobject]@{ Id = $siteId; Name = $siteName }
    }
    return $sites
}

function Get-SetupDataverseRuntimeValueRequirement {
    <#
    .SYNOPSIS
        Lists connection references and environment variables in selected solutions.
    .DESCRIPTION
        Resolves solution component types 371 and 380 from the selected DEV
        environment. Environment variables with a default value are editable but
        do not block setup; secret-type variables are marked for provider secret
        storage. Values themselves are never read from Dataverse. Environment variable
        definitions expose Required, hint, Learn more URL, input control type and
        validation metadata when the environment provides those columns.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]$Connection,
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionRecords = @()
    )

    $requirementsByName = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($solution in @($SolutionRecords)) {
        $solutionId = Get-SetupComponentSolutionId -Solution $solution
        if ([string]::IsNullOrWhiteSpace($solutionId)) {
            continue
        }

        foreach ($component in @(Get-DataverseRecord -Connection $Connection -TableName 'solutioncomponent' -Columns @('componenttype', 'objectid') -FilterValues @{ solutionid = $solutionId })) {
            $componentTypeValue = Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'componenttype'
            $objectId = [string](Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'objectid')
            if ($null -eq $componentTypeValue -or [string]::IsNullOrWhiteSpace($objectId)) {
                continue
            }

            $componentType = [int]$componentTypeValue
            $requirement = $null
            if ($componentType -eq 371) {
                $record = Get-DataverseRecord -Connection $Connection -TableName 'connectionreference' -Columns @('connectionreferenceid', 'connectionreferencelogicalname', 'connectionreferencedisplayname') -FilterValues @{ connectionreferenceid = $objectId } | Select-Object -First 1
                $name = [string](Get-OptionalObjectPropertyValue -InputObject $record -PropertyName 'connectionreferencelogicalname')
                if (-not [string]::IsNullOrWhiteSpace($name)) {
                    $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $record -PropertyName 'connectionreferencedisplayname')
                    $requirement = [pscustomobject]@{
                        Kind = 'Connection reference'
                        Name = $name
                        RuntimeName = "DataverseConnRef_$name"
                        DisplayName = $(if ([string]::IsNullOrWhiteSpace($displayName)) { $name } else { $displayName })
                        IsSensitive = $false
                        HasDefaultValue = $false
                    }
                }
            }
            elseif ($componentType -eq 380) {
                $record = Get-DataverseRecord -Connection $Connection -TableName 'environmentvariabledefinition' -Columns @('environmentvariabledefinitionid', 'schemaname', 'displayname', 'defaultvalue', 'type', 'isrequired', 'hint', 'learnmoreurl', 'inputcontrolconfig') -FilterValues @{ environmentvariabledefinitionid = $objectId } | Select-Object -First 1
                $name = [string](Get-OptionalObjectPropertyValue -InputObject $record -PropertyName 'schemaname')
                if (-not [string]::IsNullOrWhiteSpace($name)) {
                    $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $record -PropertyName 'displayname')
                    $defaultValue = Get-OptionalObjectPropertyValue -InputObject $record -PropertyName 'defaultvalue'
                    $definitionMetadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition $record
                    $requirement = [pscustomobject]@{
                        Kind = 'Environment variable'
                        Name = $name
                        RuntimeName = "DataverseEnvVar_$name"
                        DisplayName = $(if ([string]::IsNullOrWhiteSpace($displayName)) { $name } else { $displayName })
                        IsSensitive = [int](Get-OptionalObjectPropertyValue -InputObject $record -PropertyName 'type') -eq 100000005
                        HasDefaultValue = -not [string]::IsNullOrWhiteSpace([string]$defaultValue)
                        IsRequired = [bool]$definitionMetadata.IsRequired
                        Hint = [string]$definitionMetadata.Hint
                        LearnMoreUrl = [string]$definitionMetadata.LearnMoreUrl
                        InputControlType = [string]$definitionMetadata.InputControlType
                        CustomErrorMessage = [string]$definitionMetadata.CustomErrorMessage
                        InputControlConfig = [string]$definitionMetadata.InputControlConfig
                        DefinitionMetadata = $definitionMetadata
                    }
                }
            }

            if ($null -ne $requirement -and -not $requirementsByName.ContainsKey($requirement.RuntimeName)) {
                $requirementsByName.Add($requirement.RuntimeName, $requirement)
            }
        }
    }

    return @($requirementsByName.Values | Sort-Object RuntimeName)
}

function Get-SetupSolutionComponentCandidate {
    <#
    .SYNOPSIS
        Discovers plug-in assemblies, Code Apps, Power Pages code sites and complex web resources.
    .DESCRIPTION
        Uses solutioncomponent root records and resolves only the component tables
        needed by the setup editor. Web resources are grouped by their repository-like
        path prefix so a bundle can be mapped with one Folder directive. Power Pages
        code sites are the solution components whose id is a powerpagesite row with
        powerpagesitetype 2 (see Get-SetupCodeSiteRecord). Components that are not
        represented by the current Dataverse version are ignored rather than guessed
        from unrelated metadata.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]$Connection,
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionRecords = @()
    )

    $candidates = [System.Collections.Generic.List[object]]::new()
    $webResourceDetails = [System.Collections.Generic.List[object]]::new()
    $codeSiteRecords = $null

    foreach ($solution in @($SolutionRecords)) {
        $solutionId = Get-SetupComponentSolutionId -Solution $solution
        $solutionName = Get-SetupComponentSolutionName -Solution $solution
        if ([string]::IsNullOrWhiteSpace($solutionId) -or [string]::IsNullOrWhiteSpace($solutionName)) {
            continue
        }

        $components = @(Get-DataverseRecord -Connection $Connection -TableName 'solutioncomponent' -Columns @('componenttype', 'objectid', 'rootsolutioncomponentid') -FilterValues @{ solutionid = $solutionId })
        foreach ($component in $components) {
            $componentTypeValue = Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'componenttype'
            $objectId = [string](Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'objectid')
            if ($null -eq $componentTypeValue -or [string]::IsNullOrWhiteSpace($objectId)) {
                continue
            }

            $componentType = [int]$componentTypeValue
            switch ($componentType) {
                10039 {
                    $package = Get-DataverseRecord -Connection $Connection -TableName 'pluginpackage' -Columns @('pluginpackageid', 'name', 'uniquename', 'version') -FilterValues @{ pluginpackageid = $objectId } | Select-Object -First 1
                    if ($null -eq $package) {
                        continue
                    }
                    $packageName = [string](Get-OptionalObjectPropertyValue -InputObject $package -PropertyName 'uniquename')
                    if ([string]::IsNullOrWhiteSpace($packageName)) {
                        $packageName = [string](Get-OptionalObjectPropertyValue -InputObject $package -PropertyName 'name')
                    }
                    if ([string]::IsNullOrWhiteSpace($packageName)) {
                        continue
                    }
                    $candidates.Add([pscustomobject]@{
                            Id            = $objectId
                            SolutionId    = $solutionId
                            SolutionName  = $solutionName
                            Kind          = 'Plug-in package'
                            Name          = $packageName
                            DisplayName   = $packageName
                            Destination   = "pluginpackages\$packageName\package\$packageName.nupkg"
                            MatchTokens   = @($packageName)
                            ComponentType = $componentType
                            IsMapped      = $false
                            Mapping       = $null
                        })
                }
                91 {
                    $assembly = Get-DataverseRecord -Connection $Connection -TableName 'pluginassembly' -Columns @('pluginassemblyid', 'name', 'version', 'packageid') -FilterValues @{ pluginassemblyid = $objectId } | Select-Object -First 1
                    if ($null -eq $assembly) {
                        continue
                    }
                    $assemblyName = [string](Get-OptionalObjectPropertyValue -InputObject $assembly -PropertyName 'name')
                    if ([string]::IsNullOrWhiteSpace($assemblyName)) {
                        continue
                    }
                    if (-not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $assembly -PropertyName 'packageid'))) { continue }
                    $kind = 'Plug-in assembly'
                    $destination = "PluginAssemblies\$assemblyName.dll"
                    $candidates.Add([pscustomobject]@{
                            Id                 = $objectId
                            SolutionId         = $solutionId
                            SolutionName       = $solutionName
                            Kind               = $kind
                            Name               = $assemblyName
                            DisplayName        = $assemblyName
                            Destination        = $destination
                            MatchTokens        = @($assemblyName)
                            ComponentType      = $componentType
                            IsMapped            = $false
                            Mapping             = $null
                        })
                }
                300 {
                    $canvasApp = Get-DataverseRecord -Connection $Connection -TableName 'canvasapp' -Columns @('canvasappid', 'name', 'displayname', 'canvasapptype') -FilterValues @{ canvasappid = $objectId } | Select-Object -First 1
                    if ($null -eq $canvasApp -or [int](Get-OptionalObjectPropertyValue -InputObject $canvasApp -PropertyName 'canvasapptype') -ne 4) {
                        continue
                    }
                    $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $canvasApp -PropertyName 'displayname')
                    $schemaName = [string](Get-OptionalObjectPropertyValue -InputObject $canvasApp -PropertyName 'name')
                    if ([string]::IsNullOrWhiteSpace($displayName)) {
                        $displayName = $schemaName
                    }
                    if ([string]::IsNullOrWhiteSpace($displayName)) {
                        continue
                    }
                    $candidates.Add([pscustomobject]@{
                            Id                 = $objectId
                            SolutionId         = $solutionId
                            SolutionName       = $solutionName
                            Kind               = 'Code App'
                            Name               = $schemaName
                            DisplayName        = $displayName
                            Destination        = ''
                            MatchTokens        = @($displayName, $schemaName)
                            ComponentType      = $componentType
                            IsMapped            = $false
                            Mapping             = $null
                        })
                }
                61 {
                    $webResource = Get-DataverseRecord -Connection $Connection -TableName 'webresource' -Columns @('webresourceid', 'name', 'displayname', 'webresourcetype') -FilterValues @{ webresourceid = $objectId } | Select-Object -First 1
                    if ($null -eq $webResource) {
                        continue
                    }
                    $resourceName = [string](Get-OptionalObjectPropertyValue -InputObject $webResource -PropertyName 'name')
                    $resourceType = [int](Get-OptionalObjectPropertyValue -InputObject $webResource -PropertyName 'webresourcetype')
                    if ([string]::IsNullOrWhiteSpace($resourceName) -or $resourceType -notin @(1, 2, 3)) {
                        continue
                    }
                    $normalizedName = $resourceName.Replace('\', '/')
                    $slashIndex = $normalizedName.LastIndexOf('/')
                    $groupName = if ($slashIndex -gt 0) { $normalizedName.Substring(0, $slashIndex) } else { $normalizedName }
                    $webResourceDetails.Add([pscustomobject]@{
                            Id           = $objectId
                            SolutionId   = $solutionId
                            SolutionName = $solutionName
                            Name         = $normalizedName
                            GroupName    = $groupName
                            DisplayName  = [string](Get-OptionalObjectPropertyValue -InputObject $webResource -PropertyName 'displayname')
                            ResourceType = $resourceType
                        })
                }
                default {
                    # Any other component may be a Power Pages site; the site table is read lazily once.
                    if ($null -eq $codeSiteRecords) { $codeSiteRecords = Get-SetupCodeSiteRecord -Connection $Connection }
                    $codeSite = $codeSiteRecords[$objectId.ToLowerInvariant()]
                    if ($null -eq $codeSite) { continue }
                    $candidates.Add([pscustomobject]@{
                            Id                 = $objectId
                            SolutionId         = $solutionId
                            SolutionName       = $solutionName
                            Kind               = 'Code Site'
                            Name               = $codeSite.Name
                            DisplayName        = $codeSite.Name
                            Destination        = ''
                            MatchTokens        = @($codeSite.Name)
                            ComponentType      = $componentType
                            IsMapped           = $false
                            Mapping            = $null
                        })
                }
            }
        }

        # Plugin Package was added after the original solutioncomponent type catalog;
        # query its solution lookup directly when the component feed does not expose it.
        # This must run per solution, not per component: an empty component feed is
        # exactly when the fallback is needed.
        if (@($candidates | Where-Object { $_.SolutionId -eq $solutionId -and $_.Kind -eq 'Plug-in package' }).Count -eq 0) {
            $pluginPackages = @(Get-DataverseRecord -Connection $Connection -TableName 'pluginpackage' -Columns @('pluginpackageid', 'name', 'uniquename', 'version') -FilterValues @{ solutionid = $solutionId })
            foreach ($package in $pluginPackages) {
                $packageId = [string](Get-OptionalObjectPropertyValue -InputObject $package -PropertyName 'pluginpackageid')
                $packageName = [string](Get-OptionalObjectPropertyValue -InputObject $package -PropertyName 'uniquename')
                if ([string]::IsNullOrWhiteSpace($packageName)) { $packageName = [string](Get-OptionalObjectPropertyValue -InputObject $package -PropertyName 'name') }
                if ([string]::IsNullOrWhiteSpace($packageName)) { continue }
                $candidates.Add([pscustomobject]@{
                        Id = $packageId; SolutionId = $solutionId; SolutionName = $solutionName
                        Kind = 'Plug-in package'; Name = $packageName; DisplayName = $packageName
                        Destination = "pluginpackages\$packageName\package\$packageName.nupkg"
                        MatchTokens = @($packageName); ComponentType = 10039; IsMapped = $false; Mapping = $null
                    })
            }
        }
    }

    foreach ($group in @($webResourceDetails | Group-Object { "$($_.SolutionId)|$($_.GroupName)" })) {
        $items = @($group.Group)
        if ($items.Count -eq 0) {
            continue
        }
        $first = $items[0]
        $matchTokens = @($items | ForEach-Object { $_.Name; $_.GroupName } | Select-Object -Unique)
        $candidates.Add([pscustomobject]@{
                Id                 = ($items | ForEach-Object { $_.Id } | Sort-Object) -join ','
                SolutionId         = [string]$first.SolutionId
                SolutionName       = [string]$first.SolutionName
                Kind               = 'Web resource bundle'
                Name               = [string]$first.GroupName
                DisplayName        = "$(if ([string]::IsNullOrWhiteSpace([string]$first.DisplayName)) { $first.GroupName } else { $first.DisplayName }) ($($items.Count) resource$(if ($items.Count -eq 1) { '' } else { 's' }))"
                Destination        = "WebResources\$($first.GroupName.Replace('/', '\'))"
                MatchTokens        = $matchTokens
                ComponentType      = 61
                IsMapped            = $false
                Mapping             = $null
            })
    }

    return @($candidates.ToArray() | Sort-Object SolutionName, Kind, Name)
}

function Get-SetupSolutionComponentCandidateFromEnvironment {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId,
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionRecords = @()
    )

    $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl
    if ([string]::IsNullOrWhiteSpace($normalizedUrl)) {
        throw 'A Dataverse environment URL is required to discover solution components.'
    }
    if (@($SolutionRecords).Count -eq 0) {
        return @()
    }

    $accessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $normalizedUrl -TenantId $TenantId
    $connection = Invoke-WithSpectreStatus -Status 'Connecting to discover solution components...' -ScriptBlock {
        Get-DataverseConnection -Url $normalizedUrl -AccessToken $accessTokenCallback
    }
    if (-not $connection) {
        throw "Failed to connect to Dataverse environment '$normalizedUrl'."
    }

    try {
        return @(Invoke-WithSpectreStatus -Status 'Discovering plug-ins, Code Apps, Code Sites and web resources...' -ScriptBlock {
                Get-SetupSolutionComponentCandidate -Connection $connection -SolutionRecords $SolutionRecords
            })
    }
    finally {
        if ($connection -is [System.IDisposable]) {
            $connection.Dispose()
        }
    }
}

function Get-SetupSolutionComponentCandidateForRepository {
    <#
    .SYNOPSIS
        Combines live discovery with checked-in solution component facts.
    .DESCRIPTION
        Solution files provide candidates even when no environment connection is
        available. A live connection can add components that have not been exported
        yet; duplicate candidates are merged so the shared diagnostics rule emits
        only one warning per component. Connection failures are reported and the
        repository-only candidates are still returned.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyString()][string]$EnvironmentUrl = '',
        [Parameter()][string]$TenantId,
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionRecords = @()
    )

    $fileCandidates = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $RepositoryRoot -SolutionEntries $SolutionRecords)
    $scriptCandidates = @(Get-AlmSolutionScriptWebResourceCandidate -RepositoryRoot $RepositoryRoot -SolutionEntries $SolutionRecords)
    $liveCandidates = @()
    if (@($SolutionRecords).Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($EnvironmentUrl)) {
        try {
            $liveCandidates = @(Get-SetupSolutionComponentCandidateFromEnvironment `
                    -EnvironmentUrl $EnvironmentUrl `
                    -TenantId $TenantId `
                    -SolutionRecords $SolutionRecords)
        }
        catch {
            Write-Host "Could not discover solution components: $($_.Exception.Message) Component mapping remains optional; refresh it from the mapping step." -ForegroundColor Yellow
        }
    }
    return @(Merge-AlmSolutionComponentCandidate -Candidates (@($liveCandidates) + @($fileCandidates) + @($scriptCandidates)))
}

function Get-SetupComponentRelativePath {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Path
    )

    $root = [System.IO.Path]::GetFullPath($RepositoryRoot)
    $resolved = [System.IO.Path]::GetFullPath((Join-Path $root $Path))
    $prefix = $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    if (-not $resolved.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase) -and
        -not $resolved.Equals($root, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Repository path '$Path' must remain inside '$RepositoryRoot'."
    }

    if ([System.IO.Path]::IsPathRooted($Path) -or $Path -split '[/\\]' -contains '..') {
        throw "Repository path '$Path' must be relative and cannot contain '..' segments."
    }
    if (@($Path -split '[/\\]') -contains '.git') {
        # Publication restores preserved sources into the live work root, so allowing
        # .git here could overwrite Git metadata.
        throw "Repository path '$Path' cannot target Git metadata."
    }
    $relative = [System.IO.Path]::GetRelativePath($root, $resolved).Replace('\', '/')
    if ($relative -eq '.') {
        return ''
    }
    return $relative.Trim('/')
}

function Get-SetupUploadedRepositoryFile {
    <#
    .SYNOPSIS
        Lists repository files uploaded during this setup session.
    .DESCRIPTION
        Returns normalized repository-relative paths uploaded through the browser
        repository picker for one checkout. Publication snapshots these paths so the
        reset and clean step does not discard uploaded assets or schema files.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    $registry = Get-Variable -Name SetupUploadedRepositoryFiles -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $registry) {
        $script:SetupUploadedRepositoryFiles = @{}
        $registry = $script:SetupUploadedRepositoryFiles
    }
    $rootKey = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $uploadedPaths = $registry[$rootKey]
    if ($null -eq $uploadedPaths) {
        return [string[]]@()
    }
    return [string[]]@($uploadedPaths)
}

function Register-SetupUploadedRepositoryFile {
    <#
    .SYNOPSIS
        Records an uploaded repository file for publication preservation.
    .DESCRIPTION
        Tracks one normalized repository-relative file path for a checkout so the
        provider publication snapshot restores it after cleaning the working tree.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RelativePath
    )

    $registry = Get-Variable -Name SetupUploadedRepositoryFiles -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $registry) {
        $script:SetupUploadedRepositoryFiles = @{}
        $registry = $script:SetupUploadedRepositoryFiles
    }
    $rootKey = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    if (-not $registry.ContainsKey($rootKey)) {
        $registry[$rootKey] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    }
    $null = $registry[$rootKey].Add(($RelativePath -replace '\\', '/'))
}

function Get-SetupRepositoryUploadPath {
    <#
    .SYNOPSIS
        Resolves a safe repository-relative upload target.
    .DESCRIPTION
        Normalizes the relative path with Get-SetupComponentRelativePath and rejects
        missing folders and any existing component below the repository root that is a
        symbolic link or reparse point. Rejecting links keeps uploaded bytes inside the
        checkout instead of following a folder link outside it. Returns the normalized
        relative path, full target path, folder and file name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RelativePath
    )

    $normalized = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $RelativePath
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        throw 'An uploaded file needs a file name.'
    }
    $rootFull = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $segments = @($normalized.Split('/'))
    $current = $rootFull
    for ($index = 0; $index -lt $segments.Count; $index++) {
        $current = Join-Path $current $segments[$index]
        if (-not (Test-Path -LiteralPath $current)) {
            if ($index -lt ($segments.Count - 1)) {
                $folder = [string]::Join('/', $segments[0..$index])
                throw "Folder '$folder' does not exist."
            }
            break
        }
        $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Repository path '$normalized' cannot contain symbolic links or reparse points."
        }
        if ($index -lt ($segments.Count - 1) -and -not $item.PSIsContainer) {
            $folder = [string]::Join('/', $segments[0..$index])
            throw "Folder '$folder' does not exist."
        }
    }
    $fullPath = Join-Path $rootFull $normalized
    $targetFolder = [System.IO.Path]::GetFullPath((Split-Path -Path $fullPath -Parent))
    $rootPrefix = $rootFull + [System.IO.Path]::DirectorySeparatorChar
    if (-not $targetFolder.Equals($rootFull, [System.StringComparison]::OrdinalIgnoreCase) -and
        -not $targetFolder.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Repository path '$RelativePath' must remain inside '$RepositoryRoot'."
    }
    return [pscustomobject]@{
        RelativePath = $normalized
        FullPath     = $fullPath
        Folder       = if ($segments.Count -gt 1) { [string]::Join('/', $segments[0..($segments.Count - 2)]) } else { '' }
        Name         = $segments[-1]
    }
}

function Assert-SetupUploadedRepositoryFilePublishable {
    <#
    .SYNOPSIS
        Rejects uploaded files that Git ignores.
    .DESCRIPTION
        Git add -A skips files matched by .gitignore, so an ignored upload would be
        selected by configuration but omitted from the published repository. When
        the checkout is a Git working tree, this checks the path with git
        check-ignore and fails with actionable guidance instead of silently
        dropping the uploaded file. Non-Git directories such as test fixtures are
        left unchanged.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RelativePath
    )

    $rootFull = [System.IO.Path]::GetFullPath($RepositoryRoot)
    if (-not (Test-Path -LiteralPath (Join-Path $rootFull '.git'))) {
        return
    }
    & git -C $rootFull check-ignore --quiet -- $RelativePath 2>$null
    $exitCode = $LASTEXITCODE
    if ($exitCode -eq 0) {
        throw "The uploaded file '$RelativePath' is ignored by .gitignore and would not be published. Update .gitignore or choose a folder that is not ignored."
    }
    if ($exitCode -ne 1) {
        throw "Could not check whether uploaded file '$RelativePath' is ignored by Git."
    }
}

function Assert-SetupUploadedRepositoryFilesPublishable {
    <#
    .SYNOPSIS
        Rejects all tracked uploads that the checked-out branch ignores.
    .DESCRIPTION
        Run immediately before staging publication changes, after any checkout of
        the selected branch, so ignore rules from that branch's .gitignore are
        respected. Fails on the first ignored uploaded file instead of letting
        Git add -A silently omit it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    foreach ($uploadedPath in @(Get-SetupUploadedRepositoryFile -RepositoryRoot $RepositoryRoot)) {
        Assert-SetupUploadedRepositoryFilePublishable -RepositoryRoot $RepositoryRoot -RelativePath $uploadedPath
    }
}

function Save-SetupRepositoryUploadedFile {
    <#
    .SYNOPSIS
        Writes an uploaded file atomically inside a repository checkout.
    .DESCRIPTION
        Validates the target path and Git ignore rules, then creates the file with
        CreateNew so an existing file is never replaced even if it appears after path
        validation. Registers the written path for publication preservation and
        returns the normalized relative path.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter()][AllowNull()][AllowEmptyCollection()][byte[]]$Content = @()
    )

    $target = Get-SetupRepositoryUploadPath -RepositoryRoot $RepositoryRoot -RelativePath $RelativePath
    Assert-SetupUploadedRepositoryFilePublishable -RepositoryRoot $RepositoryRoot -RelativePath $target.RelativePath
    $stream = $null
    $created = $false
    try {
        $stream = [System.IO.FileStream]::new($target.FullPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        $created = $true
        if ($null -ne $Content -and $Content.Length -gt 0) {
            $stream.Write($Content, 0, $Content.Length)
        }
        $stream.Flush()
    }
    catch {
        if ($null -ne $stream) {
            $stream.Dispose()
            $stream = $null
        }
        if ($created) {
            Remove-Item -LiteralPath $target.FullPath -Force -ErrorAction SilentlyContinue
            throw
        }
        if (Test-Path -LiteralPath $target.FullPath) {
            throw "A file named '$($target.Name)' already exists in this folder."
        }
        throw
    }
    finally {
        if ($null -ne $stream) {
            $stream.Dispose()
        }
    }
    Register-SetupUploadedRepositoryFile -RepositoryRoot $RepositoryRoot -RelativePath $target.RelativePath
    return $target.RelativePath
}

function Get-SetupConfiguredSourcePath {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Solutions = @(),
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$ClassicPowerPagesSites = @()
    )

    $paths = [System.Collections.Generic.List[string]]::new()
    foreach ($solution in @($Solutions)) {
        foreach ($mapping in @((Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'mappings'))) {
            $source = [string](Get-OptionalObjectPropertyValue -InputObject $mapping -PropertyName 'source')
            if (-not [string]::IsNullOrWhiteSpace($source) -and $source -notmatch '%[^%]+%' -and -not [System.IO.Path]::IsPathRooted($source)) {
                $paths.Add($source.Replace('\', '/'))
            }
        }
        foreach ($codeApp in @((Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'codeApps'))) {
            $path = [string]$codeApp
            if (-not [string]::IsNullOrWhiteSpace($path) -and -not [System.IO.Path]::IsPathRooted($path)) {
                $paths.Add($path.Replace('\', '/'))
            }
        }
        foreach ($codeSite in @((Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'codeSites'))) {
            $path = Get-SetupSolutionCodeSitePathValue -Value $codeSite
            if (-not [string]::IsNullOrWhiteSpace($path) -and -not [System.IO.Path]::IsPathRooted($path)) {
                $paths.Add($path.Replace('\', '/'))
            }
        }
    }
    foreach ($classicSite in @($ClassicPowerPagesSites)) {
        $path = [string](Get-OptionalObjectPropertyValue -InputObject $classicSite -PropertyName 'path')
        if (-not [string]::IsNullOrWhiteSpace($path) -and -not [System.IO.Path]::IsPathRooted($path)) {
            $paths.Add($path.Replace('\', '/'))
        }
    }
    return @($paths.ToArray() | Sort-Object -Unique)
}

function Save-SetupConfiguredSourcePath {
    <#
    .SYNOPSIS
        Snapshots repository paths that publication resets and cleans.
    .DESCRIPTION
        Copies configured solution and classic Power Pages source folders plus files
        uploaded through browser setup for the same checkout into a temporary
        preservation tree, so publication does not discard uploaded assets or schema
        files. Rejects uploads ignored by Git because Git would omit them from the
        publication commit. Returns null when no paths exist.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$Solutions = @(),
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$ClassicPowerPagesSites = @()
    )

    $configuredSourcePaths = @(Get-SetupConfiguredSourcePath -Solutions $Solutions -ClassicPowerPagesSites $ClassicPowerPagesSites)
    Assert-SetupUploadedRepositoryFilesPublishable -RepositoryRoot $RepositoryRoot
    $uploadedPaths = @(Get-SetupUploadedRepositoryFile -RepositoryRoot $RepositoryRoot)
    $sourcePaths = @(@($configuredSourcePaths) + @($uploadedPaths) | Sort-Object -Unique)
    if ($sourcePaths.Count -eq 0) { return $null }
    $preservationRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('alm-setup-sources-' + [guid]::NewGuid().ToString('n'))
    New-Item -ItemType Directory -Path $preservationRoot -Force | Out-Null
    try {
        foreach ($configuredPath in $sourcePaths) {
            # Hand-edited configuration can hold traversal values; never copy from
            # outside the checkout or write them back outside it.
            try {
                $relativePath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $configuredPath
            }
            catch {
                Write-Verbose "Skipping configured source path '$configuredPath': $($_.Exception.Message)"
                continue
            }
            if ([string]::IsNullOrWhiteSpace($relativePath)) { continue }
            $sourcePath = Join-Path $RepositoryRoot $relativePath
            if (-not (Test-Path -LiteralPath $sourcePath)) { continue }
            $destinationPath = Join-Path $preservationRoot $relativePath
            New-Item -ItemType Directory -Path (Split-Path -Parent $destinationPath) -Force | Out-Null
            Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Recurse -Force
        }
        return $preservationRoot
    }
    catch {
        if (Test-Path -LiteralPath $preservationRoot) { Remove-Item -LiteralPath $preservationRoot -Recurse -Force -ErrorAction SilentlyContinue }
        throw
    }
}

function Restore-SetupConfiguredSourcePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowNull()][string]$PreservationRoot
    )
    if ([string]::IsNullOrWhiteSpace($PreservationRoot) -or -not (Test-Path -LiteralPath $PreservationRoot -PathType Container)) { return }
    $copyTree = {
        param([string]$SourcePath, [string]$DestinationPath)
        New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null
        foreach ($item in @(Get-ChildItem -LiteralPath $SourcePath -Force)) {
            $targetPath = Join-Path $DestinationPath $item.Name
            if ($item.PSIsContainer) {
                & $copyTree $item.FullName $targetPath
            }
            else {
                Copy-Item -LiteralPath $item.FullName -Destination $targetPath -Force
            }
        }
    }
    & $copyTree $PreservationRoot $RepositoryRoot
}

function Remove-SetupConfiguredSourcePreservation {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([Parameter()][AllowNull()][string]$PreservationRoot)
    if (-not [string]::IsNullOrWhiteSpace($PreservationRoot) -and (Test-Path -LiteralPath $PreservationRoot)) {
        if ($PSCmdlet.ShouldProcess($PreservationRoot, 'Remove preserved setup source files')) {
            Remove-Item -LiteralPath $PreservationRoot -Recurse -Force -ErrorAction Stop
        }
    }
}

function Get-SetupRepositoryPathEntry {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyString()][string]$RelativePath = ''
    )

    $currentRelativePath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $RelativePath
    $currentPath = if ([string]::IsNullOrWhiteSpace($currentRelativePath)) { $RepositoryRoot } else { Join-Path $RepositoryRoot $currentRelativePath }
    if (-not (Test-Path -LiteralPath $currentPath -PathType Container)) {
        throw "Repository folder '$currentRelativePath' does not exist."
    }

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($item in @(Get-ChildItem -LiteralPath $currentPath -Force | Sort-Object @{ Expression = { -not $_.PSIsContainer } }, Name)) {
        if ($item.Name -eq '.git' -or $item.Name -eq 'node_modules') {
            continue
        }
        $relativeItemPath = if ([string]::IsNullOrWhiteSpace($currentRelativePath)) { $item.Name } else { "$currentRelativePath/$($item.Name)" }
        $markers = [System.Collections.Generic.List[string]]::new()
        if ($item.PSIsContainer) {
            if (@(Get-ChildItem -LiteralPath $item.FullName -Filter '*.csproj' -File -ErrorAction SilentlyContinue).Count -gt 0) { $markers.Add('project') }
            if (Test-Path -LiteralPath (Join-Path $item.FullName 'power.config.json')) { $markers.Add('Code App') }
            if (Test-Path -LiteralPath (Join-Path $item.FullName 'powerpages.config.json')) { $markers.Add('Code Site') }
            if (Test-Path -LiteralPath (Join-Path $item.FullName 'package.json')) { $markers.Add('npm') }
        }
        $entries.Add([pscustomobject]@{
                Name         = [string]$item.Name
                RelativePath = $relativeItemPath.Replace('\', '/')
                IsDirectory  = [bool]$item.PSIsContainer
                Markers      = @($markers)
            })
    }

    return @($entries.ToArray())
}

function Get-SetupRepositoryBreadcrumb {
    <#
    .SYNOPSIS
        Builds the path segments used by the console and browser file pickers.
    .DESCRIPTION
        The first segment is always the repository root so both front ends can offer a
        one-click return. Empty paths produce only the root segment.
    .PARAMETER RelativePath
        Normalized repository-relative path.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowEmptyString()][string]$RelativePath = '')

    $crumbs = [System.Collections.Generic.List[object]]::new()
    $crumbs.Add([pscustomobject]@{ Label = 'Repository root'; Path = '' })
    $normalized = ($RelativePath -replace '\\', '/').Trim('/')
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        return @($crumbs.ToArray())
    }

    $accumulated = ''
    foreach ($segment in $normalized.Split('/')) {
        if ([string]::IsNullOrWhiteSpace($segment)) { continue }
        $accumulated = if ([string]::IsNullOrWhiteSpace($accumulated)) { $segment } else { "$accumulated/$segment" }
        $crumbs.Add([pscustomobject]@{ Label = $segment; Path = $accumulated })
    }
    return @($crumbs.ToArray())
}

function Sync-SetupRepositoryWorkingTreeFromRemote {
    <#
    .SYNOPSIS
        Fast-forwards the setup working tree before rescanning repository paths.
    .DESCRIPTION
        Refuses to merge over local changes. A disk-only refresh remains available
        when the user has placed files in the setup working tree without committing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$Branch = 'main'
    )

    if (-not (Test-Path -LiteralPath (Join-Path $RepositoryRoot '.git'))) {
        throw "Repository refresh is unavailable because '$RepositoryRoot' is not a Git working tree."
    }
    $status = @(& git -C $RepositoryRoot status --porcelain 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "Could not inspect repository changes before refresh: $($status -join ' ')"
    }
    if ($status.Count -gt 0) {
        throw 'The setup working tree has local changes. Use disk refresh, or commit/publish those changes before refreshing from the remote.'
    }

    $fetchOutput = @(& git -C $RepositoryRoot fetch origin $Branch 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "Could not fetch branch '$Branch': $($fetchOutput -join ' ')"
    }
    $mergeOutput = @(& git -C $RepositoryRoot merge --ff-only "origin/$Branch" 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "Could not fast-forward branch '$Branch': $($mergeOutput -join ' ')"
    }
}

function Select-SetupRepositoryPath {
    <#
    .SYNOPSIS
        Browses folders and files below the setup repository root.
    .DESCRIPTION
        Browser setup renders a visual picker with breadcrumbs, search and per-entry
        markers. The console renders the current directory as a table above a
        searchable choice list. Both rescan the live filesystem on every refresh, so
        files added in another window appear without leaving setup. Remote refresh is
        separate and refuses to overwrite local changes.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyString()][string]$InitialRelativePath = '',
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][switch]$AllowFiles,
        [Parameter()][string[]]$UploadExtensions = @(),
        [Parameter()][string]$RepositoryBranch = 'main',
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $currentPath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $InitialRelativePath
    if ($null -ne (Get-SetupWebHost)) {
        return Read-SetupWebRepositoryPath `
            -RepositoryRoot $RepositoryRoot `
            -InitialRelativePath $currentPath `
            -Title $Title `
            -AllowFiles:$AllowFiles `
            -UploadExtensions $UploadExtensions `
            -RepositoryBranch $RepositoryBranch `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef
    }

    while ($true) {
        $entries = @(Get-SetupRepositoryPathEntry -RepositoryRoot $RepositoryRoot -RelativePath $currentPath)
        $breadcrumb = @(Get-SetupRepositoryBreadcrumb -RelativePath $currentPath)
        $pathLabel = if ([string]::IsNullOrWhiteSpace($currentPath)) { 'repository root' } else { $currentPath }

        Write-Section -Message "$Title - $pathLabel" -GuidanceLines @(
            'Choose a folder to open it, or use the current folder.'
            'Markers identify projects, Code Apps, Code Sites and npm packages.'
            'Refresh rescans the working tree; remote refresh is fast-forward only and never overwrites local changes.'
        ) -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef

        $trail = @($breadcrumb | ForEach-Object { $_.Label }) -join ' / '
        Write-Host "Location: $trail" -ForegroundColor DarkGray

        if ($entries.Count -eq 0) {
            Write-Host 'This folder has no visible files or folders.' -ForegroundColor DarkGray
        }
        else {
            $table = New-SpectreTable -Columns @('Type', 'Name', 'Hints')
            foreach ($entry in $entries) {
                if (-not $entry.IsDirectory -and -not $AllowFiles) { continue }
                $hints = if (@($entry.Markers).Count -gt 0) { @($entry.Markers) -join ', ' } else { '' }
                Add-SpectreTableRow -Table $table -Cells @(
                    $(if ($entry.IsDirectory) { 'Folder' } else { 'File' }),
                    [string]$entry.Name,
                    $hints
                )
            }
            [Spectre.Console.AnsiConsole]::Write($table)
        }

        $labels = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $actionLabels = [System.Collections.Generic.List[string]]::new()

        $selectLabel = if ([string]::IsNullOrWhiteSpace($currentPath)) { 'Use the repository root' } else { "Use this folder: $currentPath" }
        $labels.Add($selectLabel)
        $actions.Add([pscustomobject]@{ Kind = 'Select'; Path = $currentPath })

        if (-not [string]::IsNullOrWhiteSpace($currentPath)) {
            $parentPath = Split-Path -Path $currentPath -Parent
            if ([string]::IsNullOrWhiteSpace($parentPath)) { $parentPath = '' }
            $labels.Add("Up one level: $(if ([string]::IsNullOrWhiteSpace($parentPath)) { 'repository root' } else { $parentPath })")
            $actions.Add([pscustomobject]@{ Kind = 'Enter'; Path = $parentPath.Replace('\', '/') })
        }

        foreach ($entry in $entries) {
            if (-not $entry.IsDirectory -and -not $AllowFiles) { continue }
            $kindLabel = if ($entry.IsDirectory) { 'Open folder' } else { 'Select file' }
            $markerText = if (@($entry.Markers).Count -gt 0) { " [$(@($entry.Markers) -join ', ')]" } else { '' }
            $labels.Add("$kindLabel`: $($entry.Name)$markerText")
            $actions.Add([pscustomobject]@{ Kind = if ($entry.IsDirectory) { 'Enter' } else { 'Select' }; Path = $entry.RelativePath })
        }

        $labels.Add('Refresh folder list from disk'); $actions.Add([pscustomobject]@{ Kind = 'Refresh' }); $actionLabels.Add('Refresh folder list from disk')
        if (-not [string]::IsNullOrWhiteSpace($RepositoryBranch)) {
            $labels.Add("Fetch '$RepositoryBranch' from remote and refresh"); $actions.Add([pscustomobject]@{ Kind = 'RemoteRefresh' }); $actionLabels.Add("Fetch '$RepositoryBranch' from remote and refresh")
        }
        $labels.Add('Type a path'); $actions.Add([pscustomobject]@{ Kind = 'Manual' }); $actionLabels.Add('Type a path')
        $labels.Add('Back'); $actions.Add([pscustomobject]@{ Kind = 'Back' }); $actionLabels.Add('Back')

        $selected = Select-FromMenu `
            -Title $Title `
            -Items $labels.ToArray() `
            -ActionItems $actionLabels.ToArray() `
            -ActionSectionTitle '---' `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selected) {
            return $null
        }

        $action = $actions[$selected]
        switch ($action.Kind) {
            'Select' { return [string]$action.Path }
            'Enter' { $currentPath = [string]$action.Path }
            'Refresh' { continue }
            'RemoteRefresh' {
                try {
                    Sync-SetupRepositoryWorkingTreeFromRemote -RepositoryRoot $RepositoryRoot -Branch $RepositoryBranch
                    Write-Host "Fetched '$RepositoryBranch' and refreshed the repository browser." -ForegroundColor Green
                }
                catch {
                    Write-Host "Remote refresh failed: $($_.Exception.Message)" -ForegroundColor Yellow
                }
            }
            'Manual' {
                $manualPath = Read-TextWithDefault `
                    -Prompt 'Repository-relative path' `
                    -DefaultValue $currentPath `
                    -PromptGuidanceLines @('Use / separators and do not use absolute paths or .. segments.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                try {
                    $normalizedManualPath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $manualPath.Trim()
                    $manualFullPath = Join-Path $RepositoryRoot $normalizedManualPath
                    if (-not (Test-Path -LiteralPath $manualFullPath)) {
                        throw "Path '$normalizedManualPath' does not exist in the repository."
                    }
                    if ((Test-Path -LiteralPath $manualFullPath -PathType Leaf) -and -not $AllowFiles) {
                        throw 'Select a folder, not a file, for this component.'
                    }
                    return $normalizedManualPath
                }
                catch {
                    Write-Host "Path was not accepted: $($_.Exception.Message)" -ForegroundColor Yellow
                }
            }
            'Back' { return $null }
        }
    }
}

function Get-SetupComponentMappingItem {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @()
    )

    $SolutionEntries = @($SolutionEntries | Where-Object { $null -ne $_ })
    $items = [System.Collections.Generic.List[object]]::new()
    for ($solutionIndex = 0; $solutionIndex -lt @($SolutionEntries).Count; $solutionIndex++) {
        $solution = $SolutionEntries[$solutionIndex]
        $solutionName = Get-SetupComponentSolutionName -Solution $solution
        $mappings = @((Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'mappings') | Where-Object { $null -ne $_ })
        for ($mappingIndex = 0; $mappingIndex -lt $mappings.Count; $mappingIndex++) {
            if ($null -eq $mappings[$mappingIndex]) { continue }
            $items.Add([pscustomobject]@{ Kind = 'Mapping'; SolutionIndex = $solutionIndex; ItemIndex = $mappingIndex; SolutionName = $solutionName; Value = $mappings[$mappingIndex] })
        }
        $codeApps = @((Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'codeApps') | Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace([string]$_) })
        for ($codeAppIndex = 0; $codeAppIndex -lt $codeApps.Count; $codeAppIndex++) {
            $items.Add([pscustomobject]@{ Kind = 'Code App'; SolutionIndex = $solutionIndex; ItemIndex = $codeAppIndex; SolutionName = $solutionName; Value = [string]$codeApps[$codeAppIndex] })
        }
        $codeSites = @((Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'codeSites') | Where-Object { -not [string]::IsNullOrWhiteSpace((Get-SetupSolutionCodeSitePathValue -Value $_)) })
        for ($codeSiteIndex = 0; $codeSiteIndex -lt $codeSites.Count; $codeSiteIndex++) {
            $items.Add([pscustomobject]@{ Kind = 'Code Site'; SolutionIndex = $solutionIndex; ItemIndex = $codeSiteIndex; SolutionName = $solutionName; Value = Get-SetupSolutionCodeSitePathValue -Value $codeSites[$codeSiteIndex] })
        }
    }
    return @($items.ToArray())
}

function Get-SetupComponentMappingMenuItems {
    <#
    .SYNOPSIS
        Creates selectable entries for configured component mappings and add actions.
    .DESCRIPTION
        Lists each configured mapping, Code App or Code Site with a type icon, then appends the
        custom mapping, Code App and Code Site add actions. Selecting an entry opens its focused
        editor; each add entry starts the matching add flow directly.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns selectable menu items for the configured component mappings collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @()
    )

    $SolutionEntries = @($SolutionEntries | Where-Object { $null -ne $_ })
    $menuItems = @()
    foreach ($item in @(Get-SetupComponentMappingItem -SolutionEntries $SolutionEntries)) {
        $label = if ($item.Kind -in @('Code App', 'Code Site')) {
            "$($item.Kind): $($item.Value) ($($item.SolutionName))"
        }
        else {
            "Mapping: $($item.Value.source) -> $($item.Value.destination) ($($item.SolutionName))"
        }
        $menuItems += [pscustomobject]@{
            Label  = $label
            Depth  = 1
            Icon   = switch ($item.Kind) { 'Code App' { 'codeapp' } 'Code Site' { 'codesite' } default { 'mapping' } }
            Target = [pscustomobject]@{
                Kind         = $item.Kind
                SolutionName = $item.SolutionName
                ItemIndex    = $item.ItemIndex
            }
        }
    }

    $menuItems += [pscustomobject]@{
        Label  = 'Add a mapping'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{ Kind = 'AddMapping' }
    }
    $menuItems += [pscustomobject]@{
        Label  = 'Add a Code App'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{ Kind = 'AddCodeApp' }
    }
    $menuItems += [pscustomobject]@{
        Label  = 'Add a Code Site'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{ Kind = 'AddCodeSite' }
    }
    return @($menuItems)
}

function Test-SetupComponentCandidateMapping {
    # Delegates to the shared diagnostics matcher used by BUILD.
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]$Candidate,
        [Parameter(Mandatory)]$Solution,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    return Test-AlmComponentMappingCandidate -Candidate $Candidate -Solution $Solution -RepositoryRoot $RepositoryRoot
}

function Test-SetupComponentMappingTokenMatch {
    <#
    .SYNOPSIS
        Tests whether one discovery token identifies a configured mapping path.
    .DESCRIPTION
        Wrapper over the shared diagnostics matcher so SETUP and BUILD use the same
        segment and prefix semantics. See Test-AlmComponentMappingTokenMatch.
    .PARAMETER PathText
        Configured mapping source or destination.
    .PARAMETER Token
        Candidate match token.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowEmptyString()][string]$PathText,
        [Parameter()][AllowEmptyString()][string]$Token
    )

    return Test-AlmComponentMappingTokenMatch -PathText $PathText -Token $Token
}

function Get-SetupComponentMappingStatus {
    # Delegates to the shared diagnostics matcher used by BUILD.
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Candidates = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @(),
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    return @(Get-AlmComponentMappingStatus -Candidates $Candidates -SolutionEntries $SolutionEntries -RepositoryRoot $RepositoryRoot)
}

function Get-SetupComponentMappingInputSignature {
    <#
    .SYNOPSIS
        Builds the wizard input signature for the component-mapping step.
    .DESCRIPTION
        Returns the selected solution names joined with ';'. Solution data is absent
        until the solutions step runs, and the entrypoints enable
        Set-StrictMode -Version Latest, so this must not dereference a null value.
    .PARAMETER SolutionData
        Provider solution selection result, or null before solutions are configured.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$SolutionData)

    $solutions = @(Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'Solutions' |
            Where-Object { $null -ne $_ })
    return (@($solutions | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') }) -join ';')
}

function Get-SetupComponentMappingSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$SolutionData,
        [Parameter()][AllowEmptyCollection()][object[]]$Candidates = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @(),
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    if ($null -eq $SolutionData) {
        return 'Configure solutions first'
    }
    $statuses = @(Get-SetupComponentMappingStatus -Candidates $Candidates -SolutionEntries $SolutionEntries -RepositoryRoot $RepositoryRoot)
    if ($statuses.Count -eq 0) {
        return 'None detected (optional)'
    }
    $unmapped = @($statuses | Where-Object { -not $_.IsMapped })
    if ($unmapped.Count -gt 0) {
        $kinds = @($unmapped | Group-Object { $_.Candidate.Kind } | ForEach-Object { "$($_.Count) $($_.Name.ToLowerInvariant())" })
        return "$($unmapped.Count) component$(if ($unmapped.Count -eq 1) { '' } else { 's' }) with no mapped source code: $($kinds -join ', ')"
    }
    return "$($statuses.Count) mapped component$(if ($statuses.Count -eq 1) { '' } else { 's' })"
}

function Get-SetupComponentMappingWarning {
    # Counts findings from the shared diagnostics catalog so BUILD and SETUP agree.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$SolutionData,
        [Parameter()][AllowEmptyCollection()][object[]]$Candidates = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    if ($null -eq $SolutionData) { return '' }
    $facts = @{
        ComponentCandidates        = @($Candidates)
        ScriptWebResourceCandidates = @(Get-AlmSolutionScriptWebResourceCandidate -RepositoryRoot $RepositoryRoot -SolutionEntries $SolutionEntries)
        HookStages                 = @(Get-AlmConfigurationHookStageName)
    }
    $configuration = @{ solutions = @($SolutionEntries); warningSuppressions = @($Suppressions) }
    $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $RepositoryRoot -Facts $facts)
    if ($findings.Count -eq 0) { return '' }
    $codes = @($findings | ForEach-Object { [string]$_.Code } | Select-Object -Unique | Sort-Object)
    return "$($findings.Count) solution component$(if ($findings.Count -eq 1) { ' has' } else { 's have' }) no mapped source code ($($codes -join ', '))."
}

function Show-SetupComponentMappingTable {
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Statuses = @()
    )

    $rows = @(
        foreach ($status in @($Statuses)) {
            $candidate = $status.Candidate
            , @(
                [string]$candidate.SolutionName
                [string]$candidate.DisplayName
                [string]$candidate.Kind
                $(if ($status.IsMapped) { 'Mapped' } else { 'Unmapped' })
                # Code App entries are stored as a project path string; mappings are objects.
                $(if ([bool](Get-OptionalObjectPropertyValue -InputObject $status -PropertyName 'ProvidedInSolution')) { 'Provided in solution' } elseif ($status.Mapping -is [string]) { [string]$status.Mapping } elseif ($status.Mapping) { [string](Get-OptionalObjectPropertyValue -InputObject $status.Mapping -PropertyName 'source') } else { '<not mapped>' })
                $(if ([bool](Get-OptionalObjectPropertyValue -InputObject $status -PropertyName 'ProvidedInSolution')) { [string]$candidate.Destination } elseif ($status.Mapping -is [string]) { [string]$candidate.Destination } elseif ($status.Mapping) { [string](Get-OptionalObjectPropertyValue -InputObject $status.Mapping -PropertyName 'destination') } else { [string]$candidate.Destination })
            )
        }
    )
    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = 'Solution component mappings'
                columns = @('Solution', 'Component', 'Kind', 'Status', 'Source', 'Destination')
                rows    = $rows
            })
        return
    }

    if (@($Statuses).Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[grey]No plug-ins, Code Apps, Code Sites or complex web resources were discovered.[/]')
        return
    }
    $table = New-SpectreTable -Columns @('Solution', 'Component', 'Kind', 'Status', 'Source', 'Destination')
    foreach ($row in $rows) {
        Add-SpectreTableRow -Table $table -Cells $row
    }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Read-SetupComponentSourcePath {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][AllowEmptyString()][string]$InitialRelativePath = '',
        [Parameter()][switch]$AllowFiles,
        [Parameter()][string]$RepositoryBranch = 'main',
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $locationChoice = Select-FromMenu `
        -Title "Locate source files for $Title" `
        -Items @(
            'Browse files already in the repository'
            'I will add files to the repository now, then refresh'
            'Enter a repository-relative path manually'
            'Enter an absolute path or %VARIABLE% reference'
            'Skip this mapping for now'
        ) `
        -PromptGuidanceLines @(
            'Setup works in a temporary clone of the selected repository.'
            'You can add files there or push them to the configured branch, then refresh the browser.'
            'Absolute and %VARIABLE% sources are passed to already-built output and are not checked until BUILD.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $locationChoice -or $locationChoice -eq 4) {
        return $null
    }

    if ($locationChoice -eq 3) {
        $externalPath = Read-TextWithDefault `
            -Prompt 'Absolute path or %VARIABLE% source' `
            -DefaultValue $InitialRelativePath `
            -PromptGuidanceLines @(
                'Use an absolute path or a %VARIABLE% reference accepted by SolutionPackager.'
                'BUILD resolves the value; setup cannot browse or validate it here.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ([string]::IsNullOrWhiteSpace($externalPath)) { return $null }
        $trimmedExternalPath = $externalPath.Trim()
        if (-not [System.IO.Path]::IsPathRooted($trimmedExternalPath) -and $trimmedExternalPath -notmatch '%[^%]+%') {
            Write-Host 'Enter an absolute path or a %VARIABLE% reference, or use the repository browser instead.' -ForegroundColor Yellow
            return $null
        }
        return $trimmedExternalPath
    }

    if ($locationChoice -eq 1) {
        Write-Host "Add the files below the setup repository working folder: $RepositoryRoot" -ForegroundColor Yellow
        Wait-ForUserAcknowledgement -Message 'Add the files now, then continue to refresh the repository browser.'
    }
    if ($locationChoice -eq 2) {
        $manualPath = Read-TextWithDefault -Prompt 'Repository-relative source path' -DefaultValue $InitialRelativePath -AllowEmpty -PromptGuidanceLines @(
                'Use a relative path below the repository root. The path must exist before applying setup.'
            ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ([string]::IsNullOrWhiteSpace($manualPath)) { return $null }
        try {
            $normalizedPath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $manualPath.Trim()
            $fullPath = Join-Path $RepositoryRoot $normalizedPath
            if (-not (Test-Path -LiteralPath $fullPath)) {
                throw "Path '$normalizedPath' does not exist in the repository."
            }
            if ((Test-Path -LiteralPath $fullPath -PathType Leaf) -and -not $AllowFiles) {
                throw 'Select a folder, not a file, for this component.'
            }
            return $normalizedPath
        }
        catch {
            # A typo must not abort the optional step; report it and let the user retry.
            Write-Host "Path was not accepted: $($_.Exception.Message)" -ForegroundColor Yellow
            return $null
        }
    }

    return Select-SetupRepositoryPath -RepositoryRoot $RepositoryRoot -InitialRelativePath $InitialRelativePath -Title $Title -AllowFiles:$AllowFiles -RepositoryBranch $RepositoryBranch -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
}

function Read-SetupComponentBuildCommand {
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$ExistingCommand,
        [Parameter(Mandatory)][string]$DefaultWorkingDirectory,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $hasCommand = Read-YesNo -Prompt 'Configure a BUILD command for this mapping?' -PromptGuidanceLines @(
        'The command runs before BUILD packs the solution. EXPORT never runs mapping build commands.'
    ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef -DefaultNo:($null -eq $ExistingCommand)
    if (-not $hasCommand) { return $null }
    $existingExecutable = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingCommand -PropertyName 'executable')
    $existingArguments = @((Get-OptionalObjectPropertyValue -InputObject $ExistingCommand -PropertyName 'arguments')) -join ', '
    $existingWorkingDirectory = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingCommand -PropertyName 'workingDirectory')
    $existingName = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingCommand -PropertyName 'name')
    $existingParallel = Get-OptionalObjectPropertyValue -InputObject $ExistingCommand -PropertyName 'parallel'
    $executable = Read-TextWithDefault -Prompt 'Build executable' -DefaultValue $(if ($existingExecutable) { $existingExecutable } else { 'dotnet' }) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    $argumentsText = Read-TextWithDefault -Prompt 'Build arguments (comma-separated)' -DefaultValue $existingArguments -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    $workingDirectory = Read-TextWithDefault -Prompt 'Build working directory' -DefaultValue $(if ($existingWorkingDirectory) { $existingWorkingDirectory } else { $DefaultWorkingDirectory }) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    $displayName = Read-TextWithDefault -Prompt 'Build command display name (optional)' -DefaultValue $existingName -AllowEmpty -PromptGuidanceLines @(
        'The name identifies the command in BUILD logs.'
        'Enter --remove-- to omit the display name.'
    ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    $runParallel = Read-YesNo -Prompt 'Run this command concurrently with adjacent commands that also allow parallel execution?' -PromptGuidanceLines @(
        'Consecutive commands with the same parallel setting are grouped; a sequential command starts a new group.'
    ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef -DefaultNo:($null -ne $existingParallel -and -not [bool]$existingParallel)

    # Start from the existing command so unknown or hand-edited keys survive an edit.
    $command = [ordered]@{}
    if ($ExistingCommand -is [System.Collections.IDictionary]) {
        foreach ($key in $ExistingCommand.Keys) { $command[[string]$key] = $ExistingCommand[$key] }
    }
    $command['executable'] = $executable.Trim()
    $command['arguments'] = @($argumentsText.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $command['workingDirectory'] = $workingDirectory.Trim()
    if ($null -ne $displayName) {
        if ([string]::IsNullOrWhiteSpace($displayName) -or $displayName.Trim() -ieq '--remove--') { $command.Remove('name') } else { $command['name'] = $displayName.Trim() }
    }
    if ($runParallel) { $command.Remove('parallel') } else { $command['parallel'] = $false }
    return $command
}

function Read-SetupComponentMapping {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RepositoryBranch,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter()][AllowNull()]$Candidate,
        [Parameter()][AllowNull()]$ExistingMapping,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    if ([string]::IsNullOrWhiteSpace($SolutionName)) {
        throw 'SolutionName is required to configure a component mapping.'
    }

    $existingType = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingMapping -PropertyName 'type')
    $kind = if ($Candidate) { [string]$Candidate.Kind } else { 'Custom mapping' }
    $componentName = if ($Candidate -and -not [string]::IsNullOrWhiteSpace([string]$Candidate.DisplayName)) { [string]$Candidate.DisplayName } else { $kind }
    $mappingType = if ($existingType) { $existingType } elseif ($kind -eq 'Web resource bundle') { 'Folder' } else { 'FileToFile' }
    if ($null -eq $ExistingMapping) {
        $typeChoice = Select-FromMenu -Title "Mapping type for $kind" -Items @('FileToFile - one source file to one solution file', 'Folder - map a source folder', 'FileToPath - map matching files into a solution folder') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $typeChoice) { return $null }
        $mappingType = @('FileToFile', 'Folder', 'FileToPath')[$typeChoice]
    }

    $defaultSource = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingMapping -PropertyName 'source')
    if ([string]::IsNullOrWhiteSpace($defaultSource) -and $Candidate) {
        $defaultSource = switch ($kind) {
            'Plug-in package' { 'plugins' }
            'Plug-in assembly' { 'plugins' }
            'Web resource bundle' { 'webresources' }
            default { '' }
        }
        # The browser resolves its initial path before rendering, and the usual case is
        # that the first component's folder does not exist yet.
        if (-not [string]::IsNullOrWhiteSpace($defaultSource) -and
            -not (Test-Path -LiteralPath (Join-Path $RepositoryRoot $defaultSource) -PathType Container)) {
            $defaultSource = ''
        }
    }
    $source = Read-SetupComponentSourcePath -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -Title "$kind '$componentName'" -InitialRelativePath $defaultSource -AllowFiles:($mappingType -eq 'FileToFile') -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
    if ($null -eq $source) { return $null }
    if ([string]::IsNullOrWhiteSpace($source)) {
        Write-Host 'The repository root cannot be a mapping source; choose a folder or file inside it.' -ForegroundColor Yellow
        return $null
    }
    # The pipeline requires a file for FileToFile and a directory for the other types,
    # but absolute and %VARIABLE% sources only exist in the build environment.
    $sourceIsExternal = [System.IO.Path]::IsPathRooted($source) -or $source -match '%[^%]+%'
    if (-not $sourceIsExternal) {
        $sourceFullPath = Join-Path $RepositoryRoot $source
        if ($mappingType -eq 'FileToFile') {
            if (-not (Test-Path -LiteralPath $sourceFullPath -PathType Leaf)) {
                Write-Host "FileToFile mapping source '$source' must be a file." -ForegroundColor Yellow
                return $null
            }
        }
        elseif (-not (Test-Path -LiteralPath $sourceFullPath -PathType Container)) {
            Write-Host "Mapping source '$source' must be a folder for a $mappingType mapping." -ForegroundColor Yellow
            return $null
        }
    }

    $defaultDestination = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingMapping -PropertyName 'destination')
    if ([string]::IsNullOrWhiteSpace($defaultDestination) -and $Candidate) { $defaultDestination = [string]$Candidate.Destination }
    $destination = Read-TextWithDefault -Prompt 'Solution package destination' -DefaultValue $defaultDestination -PromptGuidanceLines @(
        'Use the path from the unpacked solution, relative to solutions/<name>.',
        'For Folder use a folder. For FileToFile use a file name. For FileToPath use a destination folder.'
    ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    if ([string]::IsNullOrWhiteSpace($destination)) {
        if ($Candidate -and -not [string]::IsNullOrWhiteSpace([string]$Candidate.Destination)) {
            $destination = [string]$Candidate.Destination
        }
        else {
            throw 'A solution package destination is required.'
        }
    }

    $sourceFolder = if ($sourceIsExternal) {
        '.'
    }
    elseif (Test-Path -LiteralPath (Join-Path -Path $RepositoryRoot -ChildPath $source) -PathType Container) { $source } else { Split-Path -Path $source -Parent }
    if ([string]::IsNullOrWhiteSpace($sourceFolder)) { $sourceFolder = '.' }
    # The mapping contract allows buildCommand on every type, and non-npm sources such as
    # .NET plug-in folders also need a BUILD step, so always offer it.
    $buildCommand = Read-SetupComponentBuildCommand -ExistingCommand (Get-OptionalObjectPropertyValue -InputObject $ExistingMapping -PropertyName 'buildCommand') -DefaultWorkingDirectory $sourceFolder -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef

    $mapping = [ordered]@{ type = $mappingType; source = $source; destination = $destination }
    if ($null -ne $buildCommand) { $mapping['buildCommand'] = $buildCommand }
    return $mapping
}

function Read-SetupCodeAppPath {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RepositoryBranch,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][AllowEmptyString()][string]$InitialRelativePath = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $path = Read-SetupComponentSourcePath -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -Title $Title -InitialRelativePath $InitialRelativePath -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
    if ($null -eq $path) { return $null }
    $fullPath = Join-Path $RepositoryRoot $path
    foreach ($requiredFile in @('power.config.json', 'package.json')) {
        if (-not (Test-Path -LiteralPath (Join-Path $fullPath $requiredFile) -PathType Leaf)) {
            throw "Code App folder '$path' must contain '$requiredFile'."
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $fullPath 'package-lock.json') -PathType Leaf) -and
        -not (Test-Path -LiteralPath (Join-Path $fullPath 'npm-shrinkwrap.json') -PathType Leaf)) {
        throw "Code App folder '$path' must contain package-lock.json or npm-shrinkwrap.json."
    }
    return $path
}

function Read-SetupCodeSitePath {
    <#
    .SYNOPSIS
        Chooses and validates a Power Pages code site project folder.
    .DESCRIPTION
        A code site project holds powerpages.config.json (siteName and compiledPath), a
        package.json and an npm lock file, because BUILD runs npm ci and npm run build.
        Throws when a required file is missing so the editor can keep the existing value.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RepositoryBranch,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][AllowEmptyString()][string]$InitialRelativePath = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $path = Read-SetupComponentSourcePath -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -Title $Title -InitialRelativePath $InitialRelativePath -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
    if ($null -eq $path) { return $null }
    $fullPath = Join-Path $RepositoryRoot $path
    foreach ($requiredFile in @('powerpages.config.json', 'package.json')) {
        if (-not (Test-Path -LiteralPath (Join-Path $fullPath $requiredFile) -PathType Leaf)) {
            throw "Code Site folder '$path' must contain '$requiredFile'."
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $fullPath 'package-lock.json') -PathType Leaf) -and
        -not (Test-Path -LiteralPath (Join-Path $fullPath 'npm-shrinkwrap.json') -PathType Leaf)) {
        throw "Code Site folder '$path' must contain package-lock.json or npm-shrinkwrap.json."
    }
    return $path
}

function Add-SetupComponentMappingToSolution {
    param([Parameter(Mandatory)]$Solution, [Parameter(Mandatory)]$Mapping)
    # A missing property yields $null, and @($null) has one element, which would write a
    # $null entry into alm-config.psd1 that later build stages reject.
    $mappings = @(Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName 'mappings' | Where-Object { $null -ne $_ })
    $Solution['mappings'] = @($mappings) + @($Mapping)
}

function Add-SetupCodeSiteToSolution {
    param([Parameter(Mandatory)]$Solution, [Parameter(Mandatory)][string]$Path)
    $codeSites = @(Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName 'codeSites' | Where-Object { $null -ne $_ })
    if (@($codeSites | Where-Object { (Get-SetupSolutionCodeSitePathValue -Value $_) -ieq $Path }).Count -eq 0) {
        $Solution['codeSites'] = @($codeSites) + @($Path)
    }
}

function Add-SetupCodeAppToSolution {
    param([Parameter(Mandatory)]$Solution, [Parameter(Mandatory)][string]$Path)
    $codeApps = @(Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName 'codeApps' | Where-Object { $null -ne $_ })
    if (@($codeApps | Where-Object { [string]$_ -ieq $Path }).Count -eq 0) {
        $Solution['codeApps'] = @($codeApps) + @($Path)
    }
}

function Invoke-SetupComponentMappingEditor {
    <#
    .SYNOPSIS
        Edits optional mappings, Code App paths and Code Site paths for selected solutions.
    .DESCRIPTION
        Returns a component mapping result with editable solution entries and the
        latest discovery candidates. InitialEditTarget opens one configured item or
        starts one add action, then returns the result so a setup subitem is a direct
        edit. The editor never writes alm-config.psd1; the provider publication path
        persists the returned entries atomically with the rest of setup generation.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$Candidates = @(),
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$RepositoryBranch = 'main',
        [Parameter()][scriptblock]$RefreshDiscovery,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef,
        [Parameter()][AllowNull()][object]$InitialEditTarget
    )

    $currentSolutions = @($SolutionEntries | ForEach-Object { Copy-SetupDataValue -Value $_ })
    $currentCandidates = @($Candidates)
    $changed = $false
    $pendingTarget = $InitialEditTarget

    # A wrong folder or missing project file must return the user to the menu rather than
    # aborting the whole optional step.
    $readCodeAppPath = {
        param([string]$Title, [string]$InitialRelativePath)
        try {
            return Read-SetupCodeAppPath -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -Title $Title -InitialRelativePath $InitialRelativePath -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
        }
        catch {
            Write-Host "$($_.Exception.Message) The Code App stays unchanged; choose the folder again when it is ready." -ForegroundColor Yellow
            return $null
        }
    }
    $readCodeSitePath = {
        param([string]$Title, [string]$InitialRelativePath)
        try {
            return Read-SetupCodeSitePath -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -Title $Title -InitialRelativePath $InitialRelativePath -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
        }
        catch {
            Write-Host "$($_.Exception.Message) The Code Site stays unchanged; choose the folder again when it is ready." -ForegroundColor Yellow
            return $null
        }
    }
    $readCodeAppPublishMethod = {
        param([string]$Title, [string]$CurrentMethod)
        $methodArguments = @{
            Title                         = $Title
            Items                         = @('Patch the solution package before import (recommended)', 'Use PAC code push after import')
            PromptGuidanceDocRelativePath = $HelpDocRelativePath
            PromptGuidanceRef             = $HelpRef
        }
        if (-not [string]::IsNullOrWhiteSpace($CurrentMethod)) {
            $currentLabel = if ($CurrentMethod -eq 'pac') { 'PAC code push after import' } else { 'patch the solution package before import' }
            $methodArguments['PromptGuidanceLines'] = @("Current method: $currentLabel.")
        }
        return Select-FromMenu @methodArguments
    }

    while ($true) {
        $focusedAction = $null
        $focusedEditItem = $null
        if ($null -ne $pendingTarget) {
            $targetKind = [string](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'Kind')
            if ($targetKind -in @('AddMapping', 'AddCodeApp', 'AddCodeSite')) {
                $focusedAction = [pscustomobject]@{ Kind = $targetKind }
            }
            elseif ($targetKind -in @('Mapping', 'Code App', 'Code Site')) {
                $targetSolutionName = [string](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'SolutionName')
                $targetItemIndex = [int](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'ItemIndex')
                $focusedEditItem = @(Get-SetupComponentMappingItem -SolutionEntries $currentSolutions) |
                    Where-Object {
                        $_.Kind -eq $targetKind -and
                        [string]$_.SolutionName -eq $targetSolutionName -and
                        [int]$_.ItemIndex -eq $targetItemIndex
                    } |
                    Select-Object -First 1
                if ($null -ne $focusedEditItem) {
                    $focusedAction = [pscustomobject]@{ Kind = 'Edit' }
                }
            }
            $pendingTarget = $null
        }

        Write-Section -Message 'Configure plug-ins, Code Apps, Code Sites and web resources' -GuidanceLines @(
            'This optional step maps source-controlled files into the selected solutions.',
            'A warning remains on the main menu when a suitable discovered component is not mapped.',
            'Select a configured component to edit or remove it.',
            'Use Refresh when files or solution components are added while setup is running.'
        ) -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef
        $statuses = @(Get-SetupComponentMappingStatus -Candidates $currentCandidates -SolutionEntries $currentSolutions -RepositoryRoot $RepositoryRoot)

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $componentRows = [System.Collections.Generic.List[object]]::new()
        $items.Add('Add a custom plug-in or web resource mapping')
        $actions.Add([pscustomobject]@{ Kind = 'AddMapping' })
        $items.Add('Add a Code App')
        $actions.Add([pscustomobject]@{ Kind = 'AddCodeApp' })
        $items.Add('Add a Code Site')
        $actions.Add([pscustomobject]@{ Kind = 'AddCodeSite' })
        $items.Add('Scaffold plug-in project')
        $actions.Add([pscustomobject]@{ Kind = 'ScaffoldPlugin' })
        $items.Add('Scaffold web resource project')
        $actions.Add([pscustomobject]@{ Kind = 'ScaffoldWebResource' })
        $items.Add('Scaffold Code App project')
        $actions.Add([pscustomobject]@{ Kind = 'ScaffoldCodeApp' })
        $items.Add('Scaffold Code Site project')
        $actions.Add([pscustomobject]@{ Kind = 'ScaffoldCodeSite' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'Add'
                StartIndex = 0
                ItemCount  = 7
                IsAction   = $true
            })

        foreach ($status in @($statuses | Where-Object { -not $_.IsMapped })) {
            $items.Add("Map $($status.Candidate.Kind): $($status.Candidate.DisplayName) ($($status.Candidate.SolutionName))")
            $actions.Add([pscustomobject]@{ Kind = 'MapCandidate'; Candidate = $status.Candidate })
            $candidate = $status.Candidate
            $componentRows.Add([pscustomobject]@{
                    Cells = @(
                        [string]$candidate.SolutionName
                        [string]$candidate.DisplayName
                        [string]$candidate.Kind
                        'Unmapped'
                        '<not mapped>'
                        [string]$candidate.Destination
                    )
                })
        }

        $configuredItems = @(Get-SetupComponentMappingItem -SolutionEntries $currentSolutions)
        foreach ($item in $configuredItems) {
            if ($item.Kind -in @('Code App', 'Code Site')) {
                $configuredLabel = "$($item.Kind): $($item.Value) | Solution: $($item.SolutionName) | Status: Mapped"
                $source = [string]$item.Value
                $destination = '<not applicable>'
                $componentName = [string]$item.Value
            }
            else {
                $source = [string](Get-OptionalObjectPropertyValue -InputObject $item.Value -PropertyName 'source')
                $destination = [string](Get-OptionalObjectPropertyValue -InputObject $item.Value -PropertyName 'destination')
                $configuredLabel = "Mapping: $source -> $destination | Solution: $($item.SolutionName) | Status: Mapped"
                $componentName = "$source -> $destination"
            }
            $items.Add($configuredLabel)
            $actions.Add([pscustomobject]@{ Kind = 'Configured'; Item = $item; Label = $configuredLabel })
            $componentRows.Add([pscustomobject]@{
                    Cells = @(
                        [string]$item.SolutionName
                        $componentName
                        [string]$item.Kind
                        'Mapped'
                        $source
                        $destination
                    )
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        $componentTableStartIndex = $items.Count - $componentRows.Count
        if ($componentRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Available and configured components'
                    StartIndex = $componentTableStartIndex
                    ItemCount  = $componentRows.Count
                    IsAction   = $false
                    Columns    = @('Solution', 'Component', 'Kind', 'Status', 'Source', 'Destination')
                    Rows       = $componentRows.ToArray()
                })
        }

        $moreOptionsStartIndex = $items.Count
        $items.Add('Refresh repository and solution components')
        $actions.Add([pscustomobject]@{ Kind = 'Refresh' })
        $items.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = 2
                IsAction   = $true
            })

        $rowAction = $null
        if ($null -ne $focusedAction) {
            $action = $focusedAction
        }
        else {
            $selection = Select-FromMenu -Title 'Manage component mappings' -Items $items.ToArray() -MenuSections $menuSections.ToArray() -PreserveExistingContent -SkipPromptGuidance
            if ($null -eq $selection) {
                # Back closes the optional step the same way Done does. Returning $null would
                # discard every mapping added in this pass, which users read as data loss.
                return [pscustomobject]@{ SolutionEntries = @($currentSolutions); Candidates = @($currentCandidates); Changed = $changed }
            }
            $rowAction = Get-SetupMenuRowAction -Selection $selection
            $action = if ($null -ne $rowAction) {
                $selectedAction = $actions[$rowAction.Index]
                if ($selectedAction.Kind -ne 'Configured' -or $rowAction.Action -ne 'Remove') {
                    throw 'A component table action did not target a removable configured component.'
                }
                [pscustomobject]@{ Kind = 'Remove'; Item = $selectedAction.Item }
            }
            else {
                $actions[$selection]
            }
        }
        $actionItem = if ($null -ne $rowAction) { $action.Item } else { $null }
        if ($action.Kind -eq 'Configured') {
            $selectedItem = $action.Item
            $itemAction = Select-FromMenu `
                -Title "Manage $($action.Label)" `
                -Items @('Edit component', 'Remove component') `
                -PromptGuidanceLines @('Choose an action for this configured component.')
            if ($null -eq $itemAction) { continue }
            if ($itemAction -eq 0) {
                $focusedEditItem = $selectedItem
                $actionItem = $selectedItem
                $action = [pscustomobject]@{ Kind = 'Edit' }
            }
            else {
                $actionItem = $selectedItem
                $action = [pscustomobject]@{ Kind = 'Remove'; Item = $selectedItem }
            }
        }
        elseif ($null -ne $focusedEditItem) {
            $actionItem = $focusedEditItem
        }
        switch ($action.Kind) {
            'MapCandidate' {
                $candidate = $action.Candidate
                $solution = @($currentSolutions | Where-Object { (Get-SetupComponentSolutionName -Solution $_) -ieq [string]$candidate.SolutionName } | Select-Object -First 1)
                if ($solution.Count -eq 0) { throw "Selected solution '$($candidate.SolutionName)' is not available for mapping." }
                if ($candidate.Kind -eq 'Code App') {
                    $path = & $readCodeAppPath -Title "Code App '$($candidate.DisplayName)'" -InitialRelativePath ''
                    if ($null -ne $path) {
                        Add-SetupCodeAppToSolution -Solution $solution[0] -Path $path
                        $currentMethod = [string](Get-OptionalObjectPropertyValue -InputObject $solution[0] -PropertyName 'codeAppPublishMethod')
                        $publishMethod = & $readCodeAppPublishMethod -Title "Publish method for Code App '$($candidate.DisplayName)'" -CurrentMethod $currentMethod
                        if ($null -ne $publishMethod) { $solution[0]['codeAppPublishMethod'] = @('solution', 'pac')[$publishMethod] }
                        $changed = $true
                    }
                }
                elseif ($candidate.Kind -eq 'Code Site') {
                    $path = & $readCodeSitePath -Title "Code Site '$($candidate.DisplayName)'" -InitialRelativePath ''
                    if ($null -ne $path) {
                        Add-SetupCodeSiteToSolution -Solution $solution[0] -Path $path
                        $changed = $true
                    }
                }
                else {
                    $mapping = Read-SetupComponentMapping -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -SolutionName $candidate.SolutionName -Candidate $candidate -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                    if ($null -ne $mapping) { Add-SetupComponentMappingToSolution -Solution $solution[0] -Mapping $mapping; $changed = $true }
                }
            }
            'AddMapping' {
                if (@($currentSolutions).Count -eq 0) { Write-Host 'Select at least one solution before adding a mapping.' -ForegroundColor Yellow; continue }
                $solutionIndex = Select-FromMenu -Title 'Solution for the new mapping' -Items @($currentSolutions | ForEach-Object { Get-SetupComponentSolutionName -Solution $_ })
                if ($null -eq $solutionIndex) { continue }
                $mapping = Read-SetupComponentMapping -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -SolutionName (Get-SetupComponentSolutionName -Solution $currentSolutions[$solutionIndex]) -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $mapping) { Add-SetupComponentMappingToSolution -Solution $currentSolutions[$solutionIndex] -Mapping $mapping; $changed = $true }
            }
            'AddCodeApp' {
                if (@($currentSolutions).Count -eq 0) { Write-Host 'Select at least one solution before adding a Code App.' -ForegroundColor Yellow; continue }
                $solutionIndex = Select-FromMenu -Title 'Solution for the Code App' -Items @($currentSolutions | ForEach-Object { Get-SetupComponentSolutionName -Solution $_ })
                if ($null -eq $solutionIndex) { continue }
                $path = & $readCodeAppPath -Title 'Code App' -InitialRelativePath ''
                if ($null -ne $path) {
                    Add-SetupCodeAppToSolution -Solution $currentSolutions[$solutionIndex] -Path $path
                    $currentMethod = [string](Get-OptionalObjectPropertyValue -InputObject $currentSolutions[$solutionIndex] -PropertyName 'codeAppPublishMethod')
                    $publishMethod = & $readCodeAppPublishMethod -Title 'Code App publish method' -CurrentMethod $currentMethod
                    if ($null -ne $publishMethod) { $currentSolutions[$solutionIndex]['codeAppPublishMethod'] = @('solution', 'pac')[$publishMethod] }
                    $changed = $true
                }
            }
            'AddCodeSite' {
                if (@($currentSolutions).Count -eq 0) { Write-Host 'Select at least one solution before adding a Code Site.' -ForegroundColor Yellow; continue }
                $solutionIndex = Select-FromMenu -Title 'Solution for the Code Site' -Items @($currentSolutions | ForEach-Object { Get-SetupComponentSolutionName -Solution $_ })
                if ($null -eq $solutionIndex) { continue }
                $path = & $readCodeSitePath -Title 'Code Site' -InitialRelativePath ''
                if ($null -ne $path) {
                    Add-SetupCodeSiteToSolution -Solution $currentSolutions[$solutionIndex] -Path $path
                    $changed = $true
                }
            }
            'ScaffoldPlugin' {
                if (@($currentSolutions).Count -eq 0) { Write-Host 'Select at least one solution before scaffolding a plug-in project.' -ForegroundColor Yellow; continue }
                $solutionIndex = Select-FromMenu -Title 'Solution for the plug-in project' -Items @($currentSolutions | ForEach-Object { Get-SetupComponentSolutionName -Solution $_ })
                if ($null -eq $solutionIndex) { continue }
                $path = Read-TextWithDefault -Prompt 'Plug-in project folder (repository-relative)' -DefaultValue 'plugins/Contoso.Plugins' -PromptGuidanceLines @('Use a new folder such as plugins/Contoso.Plugins. Existing files are never overwritten.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($path)) { continue }
                $kindSelection = Select-FromMenu -Title 'Plug-in project type' -Items @('Plug-in package (recommended)', 'Traditional plug-in assembly') -PromptGuidanceLines @('Plug-in packages are the preferred packaging model.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -eq $kindSelection) { continue }
                $skipSigning = Read-YesNo -Prompt 'Skip strong-name signing for this plug-in package?' -PromptGuidanceLines @('Unsigned packages are supported; choose Yes only if you do not need signed assemblies or managed identities.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef -DefaultNo
                try {
                    $scaffold = New-SetupPluginSourceScaffold -RepositoryRoot $RepositoryRoot -ProjectPath $path -Kind $(if ($kindSelection -eq 1) { 'Assembly' } else { 'Package' }) -SkipSigning:$skipSigning
                    if ($null -ne $scaffold.Mapping) {
                        Add-SetupComponentMappingToSolution -Solution $currentSolutions[$solutionIndex] -Mapping $scaffold.Mapping
                    }
                    Write-Host "Created $($scaffold.Created.Count) plug-in starter file(s) under '$($scaffold.ProjectPath)'." -ForegroundColor Green
                    foreach ($warning in @($scaffold.Warnings)) { Write-Host $warning -ForegroundColor Yellow }
                    $changed = $true
                }
                catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
            }
            'ScaffoldWebResource' {
                if (@($currentSolutions).Count -eq 0) { Write-Host 'Select at least one solution before scaffolding a web resource project.' -ForegroundColor Yellow; continue }
                $solutionIndex = Select-FromMenu -Title 'Solution for the web resource project' -Items @($currentSolutions | ForEach-Object { Get-SetupComponentSolutionName -Solution $_ })
                if ($null -eq $solutionIndex) { continue }
                $path = Read-TextWithDefault -Prompt 'Web resource project folder (repository-relative)' -DefaultValue 'webresources/contoso' -PromptGuidanceLines @('Use a new folder such as webresources/contoso. Existing files are never overwritten.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($path)) { continue }
                $resourceName = Read-TextWithDefault -Prompt 'Web resource name' -DefaultValue (Split-Path -Leaf $path) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($resourceName)) { continue }
                $kindSelection = Select-FromMenu -Title 'Web resource project type' -Items @('Bundled Vite project (recommended)', 'Static HTML, JavaScript and CSS files') -PromptGuidanceLines @('Bundled projects build during BUILD and map the dist output.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -eq $kindSelection) { continue }
                $template = 'vanilla-ts'
                if ($kindSelection -eq 0) {
                    $templateSelection = Select-FromMenu -Title 'Vite framework template' -Items @('Vanilla TypeScript', 'React TypeScript', 'Vue TypeScript') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    if ($null -eq $templateSelection) { continue }
                    $template = @('vanilla-ts', 'react-ts', 'vue-ts')[$templateSelection]
                }
                try {
                    $scaffold = New-SetupWebResourceScaffold -RepositoryRoot $RepositoryRoot -ProjectPath $path -Name $resourceName -Kind $(if ($kindSelection -eq 1) { 'Static' } else { 'Bundled' }) -Template $template
                    if ($null -ne $scaffold.Mapping) {
                        Add-SetupComponentMappingToSolution -Solution $currentSolutions[$solutionIndex] -Mapping $scaffold.Mapping
                    }
                    Write-Host "Created $($scaffold.Created.Count) web resource starter file(s) under '$($scaffold.ProjectPath)'." -ForegroundColor Green
                    foreach ($warning in @($scaffold.Warnings)) { Write-Host $warning -ForegroundColor Yellow }
                    $changed = $true
                }
                catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
            }
            'ScaffoldCodeApp' {
                if (@($currentSolutions).Count -eq 0) { Write-Host 'Select at least one solution before scaffolding a Code App project.' -ForegroundColor Yellow; continue }
                $solutionIndex = Select-FromMenu -Title 'Solution for the Code App project' -Items @($currentSolutions | ForEach-Object { Get-SetupComponentSolutionName -Solution $_ })
                if ($null -eq $solutionIndex) { continue }
                $path = Read-TextWithDefault -Prompt 'Code App project folder (repository-relative)' -DefaultValue 'code-apps/contoso-code-app' -PromptGuidanceLines @('Use a new folder such as code-apps/contoso-code-app. Existing files are never overwritten.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($path)) { continue }
                $displayName = Read-TextWithDefault -Prompt 'Code App display name' -DefaultValue (Split-Path -Leaf $path) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($displayName)) { continue }
                $environmentId = Read-TextWithDefault -Prompt 'Power Platform environment ID for pa app init (leave empty to initialize later)' -DefaultValue '' -AllowEmpty -PromptGuidanceLines @('When supplied, setup runs pa app init with the published Power Apps CLI. Otherwise initialize with pa app init before mapping the app.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                try {
                    $scaffold = New-SetupCodeAppScaffold -RepositoryRoot $RepositoryRoot -ProjectPath $path -DisplayName $displayName -EnvironmentId ([string]$environmentId)
                    if ($null -ne $scaffold.Mapping -and [string]$scaffold.Mapping.Kind -eq 'CodeApp') {
                        Add-SetupCodeAppToSolution -Solution $currentSolutions[$solutionIndex] -Path ([string]$scaffold.Mapping.Path)
                        $currentSolutions[$solutionIndex]['codeAppPublishMethod'] = [string]$scaffold.Mapping.PublishMethod
                    }
                    Write-Host "Created $($scaffold.Created.Count) Code App starter file(s) under '$($scaffold.ProjectPath)'." -ForegroundColor Green
                    foreach ($warning in @($scaffold.Warnings)) { Write-Host $warning -ForegroundColor Yellow }
                    $changed = $true
                }
                catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
            }
            'ScaffoldCodeSite' {
                if (@($currentSolutions).Count -eq 0) { Write-Host 'Select at least one solution before scaffolding a Code Site project.' -ForegroundColor Yellow; continue }
                $solutionIndex = Select-FromMenu -Title 'Solution for the Code Site project' -Items @($currentSolutions | ForEach-Object { Get-SetupComponentSolutionName -Solution $_ })
                if ($null -eq $solutionIndex) { continue }
                $path = Read-TextWithDefault -Prompt 'Code Site project folder (repository-relative)' -DefaultValue 'code-sites/contoso-portal' -PromptGuidanceLines @('Use a new folder such as code-sites/contoso-portal. Existing files are never overwritten.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($path)) { continue }
                $siteName = Read-TextWithDefault -Prompt 'Power Pages site name' -DefaultValue (Split-Path -Leaf $path) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($siteName)) { continue }
                $templateSelection = Select-FromMenu -Title 'Code site front-end template' -Items @('React TypeScript (recommended)', 'Vue TypeScript', 'Vanilla TypeScript') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -eq $templateSelection) { continue }
                try {
                    $scaffold = New-SetupCodeSiteScaffold -RepositoryRoot $RepositoryRoot -ProjectPath $path -SiteName $siteName -Template @('react-ts', 'vue-ts', 'vanilla-ts')[$templateSelection]
                    if (-not [string]::IsNullOrWhiteSpace([string]$scaffold.CodeSitePath)) {
                        Add-SetupCodeSiteToSolution -Solution $currentSolutions[$solutionIndex] -Path ([string]$scaffold.CodeSitePath)
                    }
                    Write-Host "Created $($scaffold.Created.Count) Code Site starter file(s) under '$($scaffold.ProjectPath)'." -ForegroundColor Green
                    foreach ($warning in @($scaffold.Warnings)) { Write-Host $warning -ForegroundColor Yellow }
                    $changed = $true
                }
                catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
            }
            'Edit' {
                if ($null -ne $actionItem) {
                    $item = $actionItem
                }
                elseif ($null -ne $focusedEditItem) {
                    $item = $focusedEditItem
                }
                else {
                    $labels = @($configuredItems | ForEach-Object {
                            if ($_.Kind -in @('Code App', 'Code Site')) { "$($_.Kind): $($_.Value) ($($_.SolutionName))" } else { "Mapping: $($_.Value.source) -> $($_.Value.destination) ($($_.SolutionName))" }
                        })
                    $editIndex = Select-FromMenu -Title 'Select a configured component' -Items $labels
                    if ($null -eq $editIndex) { continue }
                    $item = $configuredItems[$editIndex]
                }
                $solution = $currentSolutions[$item.SolutionIndex]
                if ($item.Kind -eq 'Code App') {
                    $path = & $readCodeAppPath -Title "Code App '$($item.Value)'" -InitialRelativePath ([string]$item.Value)
                    if ($null -ne $path) {
                        $codeApps = @($solution.codeApps); $codeApps[$item.ItemIndex] = $path; $solution['codeApps'] = $codeApps; $changed = $true
                        $currentMethod = [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'codeAppPublishMethod')
                        $publishMethod = & $readCodeAppPublishMethod -Title 'Code App publish method' -CurrentMethod $currentMethod
                        if ($null -ne $publishMethod) { $solution['codeAppPublishMethod'] = @('solution', 'pac')[$publishMethod]; $changed = $true }
                    }
                }
                elseif ($item.Kind -eq 'Code Site') {
                    $path = & $readCodeSitePath -Title "Code Site '$($item.Value)'" -InitialRelativePath ([string]$item.Value)
                    if ($null -ne $path) {
                        $codeSites = @($solution.codeSites)
                        $existing = $codeSites[$item.ItemIndex]
                        if ($existing -is [System.Collections.IDictionary]) { $existing['path'] = $path; $codeSites[$item.ItemIndex] = $existing }
                        else { $codeSites[$item.ItemIndex] = $path }
                        $solution['codeSites'] = $codeSites; $changed = $true
                    }
                }
                else {
                    $mapping = Read-SetupComponentMapping -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -SolutionName $item.SolutionName -ExistingMapping $item.Value -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                    if ($null -ne $mapping) { $mappings = @($solution.mappings); $mappings[$item.ItemIndex] = $mapping; $solution['mappings'] = $mappings; $changed = $true }
                }
            }
            'Remove' {
                if ($null -ne $actionItem) {
                    $item = $actionItem
                }
                else {
                    throw 'A component removal action did not identify a configured component.'
                }
                $solution = $currentSolutions[$item.SolutionIndex]
                $confirm = Read-YesNo -Prompt "Remove this $($item.Kind) from the setup configuration?" -DefaultNo
                if (-not $confirm) { continue }
                if ($item.Kind -eq 'Code App') { $solution['codeApps'] = @($solution.codeApps | Where-Object { $_ -ne $item.Value }) }
                elseif ($item.Kind -eq 'Code Site') { $solution['codeSites'] = @($solution.codeSites | Where-Object { (Get-SetupSolutionCodeSitePathValue -Value $_) -ne $item.Value }) }
                else { $solution['mappings'] = @($solution.mappings | Where-Object { $_ -ne $item.Value }) }
                $changed = $true
            }
            'Refresh' {
                if ($RefreshDiscovery) {
                    $refreshResult = & $RefreshDiscovery
                    if ($refreshResult -and $refreshResult.PSObject.Properties.Name -contains 'Candidates') { $currentCandidates = @($refreshResult.Candidates) }
                }
                Write-Host 'Repository and solution component discovery refreshed.' -ForegroundColor Green
            }
            'Done' {
                return [pscustomobject]@{ SolutionEntries = @($currentSolutions); Candidates = @($currentCandidates); Changed = $changed }
            }
        }

        if ($null -ne $focusedAction) {
            return [pscustomobject]@{ SolutionEntries = @($currentSolutions); Candidates = @($currentCandidates); Changed = $changed }
        }
    }
}
