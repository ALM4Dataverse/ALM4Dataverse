function Copy-SetupDataValue {
    # Deep-copies dictionaries and arrays so editor changes do not mutate imported
    # configuration or cached wizard state; scriptblocks remain shared.
    param($Value)

    if ($null -eq $Value) {
        return $null
    }
    if ($Value -is [System.Collections.IDictionary]) {
        # Preserve an intentional ordered map so serialization keeps its keys in the
        # order the editor defined; imported hashtables have no stable order.
        $copy = if ($Value -is [System.Collections.Specialized.OrderedDictionary]) { [ordered]@{} } else { @{} }
        foreach ($key in $Value.Keys) {
            $copy[$key] = Copy-SetupDataValue -Value $Value[$key]
        }
        return $copy
    }
    if ($Value -is [System.Array] -or $Value -is [System.Collections.IList]) {
        return ,@(foreach ($item in $Value) { Copy-SetupDataValue -Value $item })
    }
    return $Value
}

function Get-SetupDataValue {
    # Returns an optional data-entry property without throwing for string entries.
    param(
        $Entry,
        [Parameter(Mandatory)][string]$Name
    )

    if ($Entry -is [System.Collections.IDictionary] -and $Entry.Contains($Name)) {
        return ,$Entry[$Name]
    }
    return $null
}

function Get-SetupDataFetchXmlTableName {
    param([Parameter(Mandatory)][string]$FetchXml)

    try {
        [xml]$document = $FetchXml
    }
    catch {
        throw "fetchXml is not valid XML: $($_.Exception.Message)"
    }
    $entities = @($document.SelectNodes('/fetch/entity'))
    if ($entities.Count -ne 1) {
        throw 'fetchXml must contain exactly one top-level entity element.'
    }
    $inferredTableName = [string]$entities[0].GetAttribute('name')
    if ([string]::IsNullOrWhiteSpace($inferredTableName)) {
        throw 'The fetchXml entity element must set a name attribute.'
    }
    return $inferredTableName
}

function Get-SetupDataTableName {
    # FetchXML entries omit tableName because the runtime infers it from the single
    # top-level entity; setup needs the same value for labels, paths and dependencies.
    param($Entry)

    $tableName = [string](Get-SetupDataValue -Entry $Entry -Name 'tableName')
    $fetchXml = [string](Get-SetupDataValue -Entry $Entry -Name 'fetchXml')
    if (-not [string]::IsNullOrWhiteSpace($fetchXml)) {
        $inferredTableName = Get-SetupDataFetchXmlTableName -FetchXml $fetchXml
        if (-not [string]::IsNullOrWhiteSpace($tableName) -and $tableName.Trim() -ine $inferredTableName) {
            throw "Data entry tableName '$($tableName.Trim())' does not match the fetchXml entity '$inferredTableName'."
        }
        return $inferredTableName
    }
    return $tableName.Trim()
}

function Get-SetupDataverseTableDisplayName {
    param($Metadata, [Parameter(Mandatory)][string]$LogicalName)

    foreach ($propertyName in @('DisplayCollectionName', 'DisplayName')) {
        $value = Get-OptionalObjectPropertyValue -InputObject $Metadata -PropertyName $propertyName
        if ($null -eq $value) {
            continue
        }
        if ($value -is [string]) {
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                return $value
            }
            continue
        }
        $localized = Get-OptionalObjectPropertyValue -InputObject $value -PropertyName 'UserLocalizedLabel'
        if ($null -ne $localized) {
            $label = [string](Get-OptionalObjectPropertyValue -InputObject $localized -PropertyName 'Label')
            if (-not [string]::IsNullOrWhiteSpace($label)) {
                return $label
            }
        }
        $label = [string](Get-OptionalObjectPropertyValue -InputObject $value -PropertyName 'Label')
        if (-not [string]::IsNullOrWhiteSpace($label)) {
            return $label
        }
    }
    return $LogicalName
}

function Get-SetupDataverseTableInfo {
    param([Parameter(Mandatory)]$Connection)

    return Get-DataverseEntityMetadata `
        -Connection $Connection `
        -ExcludeAttributes `
        -ExcludePrivileges `
        -ExcludeRelationships
}

function Get-SetupDataverseTableList {
    <#
    .SYNOPSIS
        Lists every table in a Dataverse environment for the data editor.
    .DESCRIPTION
        Connects with the setup tenant credentials, retrieves entity metadata
        without attributes, privileges or relationships, and returns unique
        LogicalName/DisplayName pairs sorted for a searchable menu. The connection
        is disposed on both success and failure. Connection and metadata failures
        propagate so callers can fall back to typed table names.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId
    )

    $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl
    if ([string]::IsNullOrWhiteSpace($normalizedUrl)) {
        throw 'A Dataverse environment URL is required to list tables.'
    }
    $accessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $normalizedUrl -TenantId $TenantId
    $connection = Invoke-WithSpectreStatus -Status 'Connecting to the Dataverse environment to list tables...' -ScriptBlock {
        Get-DataverseConnection -Url $normalizedUrl -AccessToken $accessTokenCallback
    }
    if (-not $connection) {
        throw "Failed to connect to Dataverse environment '$normalizedUrl'."
    }

    try {
        $metadata = @(Invoke-WithSpectreStatus -Status 'Retrieving Dataverse tables...' -ScriptBlock {
                Get-SetupDataverseTableInfo -Connection $connection
            })
        $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $tables = [System.Collections.Generic.List[object]]::new()
        foreach ($entity in $metadata) {
            $logicalName = [string](Get-OptionalObjectPropertyValue -InputObject $entity -PropertyName 'LogicalName')
            if ([string]::IsNullOrWhiteSpace($logicalName) -or -not $seen.Add($logicalName)) {
                continue
            }
            $tables.Add([pscustomobject]@{
                    LogicalName = $logicalName
                    DisplayName = Get-SetupDataverseTableDisplayName -Metadata $entity -LogicalName $logicalName
                })
        }
        return @($tables.ToArray() | Sort-Object DisplayName, LogicalName)
    }
    finally {
        if ($connection -is [System.IDisposable]) {
            $connection.Dispose()
        }
    }
}

function Get-SetupDataverseFetchXmlRecord {
    param(
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][string]$FetchXml
    )

    return Get-DataverseRecord -Connection $Connection -FetchXml $FetchXml | Select-Object -First 1
}

function Test-SetupDataverseFetchXml {
    <#
    .SYNOPSIS
        Executes a FetchXML query to validate it against a Dataverse environment.
    .DESCRIPTION
        Connects with setup credentials, retrieves at most one record through
        Get-DataverseRecord, and disposes the connection. Empty result sets pass;
        query syntax, entity, attribute and relationship failures propagate to the
        editor so the user can correct the FetchXML.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId,
        [Parameter(Mandatory)][string]$FetchXml
    )

    if ([string]::IsNullOrWhiteSpace($FetchXml)) {
        throw 'FetchXML is required to validate a query.'
    }
    $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl
    if ([string]::IsNullOrWhiteSpace($normalizedUrl)) {
        throw 'A Dataverse environment URL is required to validate FetchXML.'
    }
    $accessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $normalizedUrl -TenantId $TenantId
    $connection = Invoke-WithSpectreStatus -Status 'Connecting to the Dataverse environment to validate FetchXML...' -ScriptBlock {
        Get-DataverseConnection -Url $normalizedUrl -AccessToken $accessTokenCallback
    }
    if (-not $connection) {
        throw "Failed to connect to Dataverse environment '$normalizedUrl'."
    }

    try {
        Invoke-WithSpectreStatus -Status 'Validating FetchXML...' -ScriptBlock {
            Get-SetupDataverseFetchXmlRecord -Connection $connection -FetchXml $FetchXml
        } | Out-Null
    }
    finally {
        if ($connection -is [System.IDisposable]) {
            $connection.Dispose()
        }
    }
}

function Get-SetupDataTableLabel {
    param($Table)

    $logicalName = [string](Get-OptionalObjectPropertyValue -InputObject $Table -PropertyName 'LogicalName')
    $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $Table -PropertyName 'DisplayName')
    if ([string]::IsNullOrWhiteSpace($displayName)) {
        return $logicalName
    }
    if ($displayName -ieq $logicalName) {
        return $displayName
    }
    return "$displayName ($logicalName)"
}

function Get-SetupDataJobName {
    # The dependency identifier defaults to the table logical name.
    param($Entry)

    $name = [string](Get-SetupDataValue -Entry $Entry -Name 'name')
    if (-not [string]::IsNullOrWhiteSpace($name)) {
        return $name
    }
    return Get-SetupDataTableName -Entry $Entry
}

function Get-SetupDataEntryPath {
    param($Entry)

    $path = [string](Get-SetupDataValue -Entry $Entry -Name 'path')
    if (-not [string]::IsNullOrWhiteSpace($path)) {
        return $path.Replace('\', '/').TrimEnd('/')
    }
    return "data/$(Get-SetupDataTableName -Entry $Entry)"
}

function Get-SetupDataEntryLabel {
    # Compact menu label: dependency name, table and folder.
    param($Entry)

    $name = Get-SetupDataJobName -Entry $Entry
    $tableName = Get-SetupDataTableName -Entry $Entry
    $label = if (-not [string]::IsNullOrWhiteSpace($tableName) -and $name -ine $tableName) {
        "$name ($tableName)"
    }
    else {
        $name
    }
    $path = Get-SetupDataEntryPath -Entry $Entry
    if (-not [string]::IsNullOrWhiteSpace($path)) {
        return "$label -> $path"
    }
    return $label
}

function ConvertTo-SetupDataEntryArray {
    # Normalizes string shorthand and rejects values the runtime cannot consume.
    param($Data)

    if ($null -eq $Data) {
        return
    }
    if ($Data -isnot [array]) {
        throw 'The data setting must be an array; wrap a single entry in @().'
    }
    $entries = @(foreach ($item in $Data) {
        if ($item -is [string]) {
            if ([string]::IsNullOrWhiteSpace($item)) {
                throw 'A data entry string must be a non-empty table name.'
            }
            @{ tableName = $item.Trim() }
        }
        elseif ($item -is [System.Collections.IDictionary]) {
            Copy-SetupDataValue -Value $item
        }
        else {
            throw 'Each data entry must be a table name string or a hashtable.'
        }
    })
    return $entries
}

function Get-SetupDataEntriesFromConfig {
    <#
    .SYNOPSIS
        Reads the committed data entries for the setup editor.
    .DESCRIPTION
        Missing files and missing/null data return no entries. String shorthand is
        converted to a hashtable so the editor can update individual properties.
        Imported and invalid data errors propagate with setup context.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string]$ConfigPath)

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        return @()
    }
    $configuration = Get-AlmConfigForSetup -ConfigPath $ConfigPath
    if (-not $configuration.Contains('data')) {
        return @()
    }
    return ConvertTo-SetupDataEntryArray -Data $configuration['data']
}

# The pipelines validate dataJobs.maxParallel as an Int32 from 1 to 8 and use 2 when
# the key is missing, null or blank. Setup mirrors those checks so it cannot write a
# value that EXPORT, BUILD or DEPLOY would reject.
$script:SetupDataJobMinMaxParallel = 1
$script:SetupDataJobMaxMaxParallel = 8
$script:SetupDataJobDefaultMaxParallel = 2

function Get-SetupDataJobSettings {
    <#
    .SYNOPSIS
        Reads the dataJobs scheduler settings from an imported alm-config.psd1 hashtable.
    .DESCRIPTION
        MaxParallel is the explicit concurrency limit, or null when the key is missing,
        null or blank and the shared default applies. An unsupported committed value is
        retained in MaxParallelRaw with MaxParallelError so setup can report it and
        refuse to publish instead of silently replacing hand-edited configuration.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the data job scheduler settings collection consumed by the setup editors.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $settings = [pscustomobject]@{
        MaxParallel      = $null
        MaxParallelRaw   = $null
        MaxParallelError = ''
    }
    if ($null -eq $Config -or -not $Config.Contains('dataJobs') -or $null -eq $Config['dataJobs']) {
        return $settings
    }

    $dataJobs = $Config['dataJobs']
    if ($dataJobs -isnot [System.Collections.IDictionary]) {
        $settings.MaxParallelRaw = $dataJobs
        $settings.MaxParallelError = 'dataJobs must be a hashtable.'
        return $settings
    }
    if (-not $dataJobs.Contains('maxParallel') -or $null -eq $dataJobs['maxParallel']) {
        return $settings
    }

    $configuredValue = $dataJobs['maxParallel']
    if ($configuredValue -is [string] -and [string]::IsNullOrEmpty($configuredValue)) {
        return $settings
    }

    $settings.MaxParallelRaw = $configuredValue
    if (
        $configuredValue -is [int] -and
        $configuredValue -ge $script:SetupDataJobMinMaxParallel -and
        $configuredValue -le $script:SetupDataJobMaxMaxParallel
    ) {
        $settings.MaxParallel = $configuredValue
    }
    else {
        $displayValue = if ($configuredValue -is [ValueType]) { [string]$configuredValue } else { 'a non-scalar value' }
        $settings.MaxParallelError = "dataJobs.maxParallel must be an integer between 1 and 8; found '$displayValue'."
    }
    return $settings
}

function Get-SetupDataJobSettingsFromConfig {
    <#
    .SYNOPSIS
        Reads the committed dataJobs scheduler settings for the setup editor.
    .DESCRIPTION
        A missing file reports the shared defaults. Import errors propagate with setup
        context through Get-AlmConfigForSetup.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$ConfigPath)

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        return Get-SetupDataJobSettings -Config $null
    }
    return Get-SetupDataJobSettings -Config (Get-AlmConfigForSetup -ConfigPath $ConfigPath)
}

function Copy-SetupDataJobSettings {
    # Copies the editable scheduler fields so an editor can compare its result with
    # the state it opened without sharing mutable references.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Copies the data job scheduler settings collection consumed by the setup editors.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()]$Settings)

    return [pscustomobject]@{
        MaxParallel      = Get-OptionalObjectPropertyValue -InputObject $Settings -PropertyName 'MaxParallel'
        MaxParallelRaw   = Get-OptionalObjectPropertyValue -InputObject $Settings -PropertyName 'MaxParallelRaw'
        MaxParallelError = [string](Get-OptionalObjectPropertyValue -InputObject $Settings -PropertyName 'MaxParallelError')
    }
}

function Get-SetupDataJobEffectiveMaxParallel {
    # Returns the value the pipelines use: the explicit limit or the shared default.
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter()][AllowNull()]$Settings)

    $maxParallel = Get-OptionalObjectPropertyValue -InputObject $Settings -PropertyName 'MaxParallel'
    if ($null -eq $maxParallel) {
        return $script:SetupDataJobDefaultMaxParallel
    }
    return [int]$maxParallel
}

function Get-SetupDataJobSettingError {
    <#
    .SYNOPSIS
        Returns the validation error for a scheduler settings value, or an empty string.
    .DESCRIPTION
        Reports an unsupported committed value retained by Get-SetupDataJobSettings and
        validates values supplied by an editor with the same Int32 range the pipelines
        enforce.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()]$Settings)

    if ($null -eq $Settings) {
        return ''
    }
    $committedError = [string](Get-OptionalObjectPropertyValue -InputObject $Settings -PropertyName 'MaxParallelError')
    if (-not [string]::IsNullOrWhiteSpace($committedError)) {
        return $committedError
    }
    $maxParallel = Get-OptionalObjectPropertyValue -InputObject $Settings -PropertyName 'MaxParallel'
    if ($null -eq $maxParallel) {
        return ''
    }
    if (
        $maxParallel -isnot [int] -or
        $maxParallel -lt $script:SetupDataJobMinMaxParallel -or
        $maxParallel -gt $script:SetupDataJobMaxMaxParallel
    ) {
        return "dataJobs.maxParallel must be an integer between $($script:SetupDataJobMinMaxParallel) and $($script:SetupDataJobMaxMaxParallel)."
    }
    return ''
}

function Test-SetupDataJobSettingsEqual {
    # Compares the explicit limit only: null means the shared default applies, which
    # differs from writing the same value explicitly so a reset still changes the file.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()]$Original,
        [Parameter()][AllowNull()]$Proposed
    )

    $originalValue = Get-OptionalObjectPropertyValue -InputObject $Original -PropertyName 'MaxParallel'
    $proposedValue = Get-OptionalObjectPropertyValue -InputObject $Proposed -PropertyName 'MaxParallel'
    if ($null -eq $originalValue -and $null -eq $proposedValue) {
        return $true
    }
    if ($null -eq $originalValue -or $null -eq $proposedValue) {
        return $false
    }
    return ($originalValue -is [int] -and $proposedValue -is [int] -and $originalValue -eq $proposedValue)
}

function Get-SetupDataJobSettingsValueLabel {
    # Formats the explicit limit for menu rows, including invalid committed values.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()]$Settings)

    if (-not [string]::IsNullOrWhiteSpace((Get-SetupDataJobSettingError -Settings $Settings))) {
        return 'invalid (expected 1 through 8)'
    }
    $maxParallel = Get-SetupDataJobEffectiveMaxParallel -Settings $Settings
    if ($maxParallel -eq 1) {
        return '1 (sequential)'
    }
    if ($null -eq (Get-OptionalObjectPropertyValue -InputObject $Settings -PropertyName 'MaxParallel')) {
        return "$maxParallel (default)"
    }
    return [string]$maxParallel
}

function Get-SetupDataJobSettingsSummary {
    <#
    .SYNOPSIS
        Summarises the scheduler limit for the setup map and preview.
    .DESCRIPTION
        Shows whether the limit is the shared default or an explicit override and calls
        out the sequential mode so the data summary identifies the effective behavior.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()]$Settings)

    return "max parallel data jobs: $(Get-SetupDataJobSettingsValueLabel -Settings $Settings)"
}

function ConvertFrom-SetupDataText {
    <#
    .SYNOPSIS
        Parses a text data expression and returns normalized entries.
    .DESCRIPTION
        The text is a PowerShell data expression for the complete data array. It is
        placed in a temporary PSD1 so Import-PowerShellDataFile enforces the same
        restrictions as alm-config.psd1. The result is structurally validated.
    .PARAMETER OtherEntries
        Entries outside the expression that its dependsOn values may name. The entry
        editor passes the other configured jobs so an edited entry can keep a sibling
        dependency; the full data-array editor leaves this empty.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [Parameter()][AllowEmptyCollection()][object[]]$OtherEntries = @()
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        throw 'Enter a PowerShell data expression for the data array.'
    }
    $content = "@{`n    data = $Text`n}`n"
    $configuration = ConvertFrom-AlmConfigContentForSetup -ConfigContent $content
    $entries = ConvertTo-SetupDataEntryArray -Data $configuration['data']
    Test-SetupDataEntry -Entries (@($OtherEntries) + @($entries))
    return $entries
}

function Test-SetupDataEntry {
    <#
    .SYNOPSIS
        Validates setup data entries before they are written to alm-config.psd1.
    .DESCRIPTION
        Checks hashtable shape, table/fetchXml presence, unique job names and
        folders, and dependency references and cycles. The pipeline repeats fuller
        cmdlet-level validation; this keeps obvious editor mistakes local.
    #>
    [CmdletBinding()]
    param([Parameter()][AllowEmptyCollection()][object[]]$Entries = @())

    $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $paths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $entriesByName = @{}
    foreach ($entry in @($Entries)) {
        if ($entry -isnot [System.Collections.IDictionary]) {
            throw 'Each data entry must be a hashtable.'
        }
        $tableName = Get-SetupDataTableName -Entry $entry
        if ([string]::IsNullOrWhiteSpace($tableName)) {
            throw "A data entry must set tableName or fetchXml. Entry: '$($entry | ConvertTo-Json -Compress -Depth 5)'"
        }
        if ($tableName -notmatch '^[A-Za-z][A-Za-z0-9_]*$') {
            throw "Data entry tableName '$tableName' is not a valid table logical name."
        }
        if (-not [string]::IsNullOrWhiteSpace([string](Get-SetupDataValue -Entry $entry -Name 'fetchXml'))) {
            $incompatibleProperties = @('columns', 'excludeColumns', 'filterValues', 'excludeFilterValues', 'excludeFilterOr', 'activeOnly', 'orderBy', 'top')
            $configuredProperties = @($incompatibleProperties | Where-Object { $null -ne (Get-SetupDataValue -Entry $entry -Name $_) })
            if ($configuredProperties.Count -gt 0) {
                throw "Data entry '$tableName' combines fetchXml with $($configuredProperties -join ', '). Use one query style per entry."
            }
        }

        $name = Get-SetupDataJobName -Entry $entry
        if ($entry.Contains('name') -and $null -ne $entry['name'] -and
            ($entry['name'] -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$entry['name']))) {
            # Get-AlmDataEntry rejects an explicit blank or non-string name instead
            # of falling back to tableName; block it before setup writes the entry.
            throw "Data entry '$tableName' property 'name' must be a non-empty string."
        }
        if ([string]::IsNullOrWhiteSpace($name)) {
            throw 'Each data entry needs a dependency name or tableName.'
        }
        if (-not $names.Add($name)) {
            throw "Data job name '$name' is used more than once. Set a unique 'name' on entries that share a table."
        }
        $entriesByName[$name] = $entry

        $path = Get-SetupDataEntryPath -Entry $entry
        if (-not $paths.Add($path)) {
            throw "Data folder '$path' is used by more than one entry."
        }
        if ($path.StartsWith('/') -or $path -match '^[A-Za-z]:' -or @($path.Split('/') | Where-Object { $_ -in @('', '.', '..') }).Count -gt 0) {
            throw "Data folder '$path' must be a relative path without '.' or '..' segments."
        }
    }

    $dataDependenciesByName = @{}
    foreach ($entry in @($Entries)) {
        $name = Get-SetupDataJobName -Entry $entry
        $dependsOn = Get-SetupDataValue -Entry $entry -Name 'dependsOn'
        $resolvedDataDependencies = [System.Collections.Generic.List[string]]::new()
        if ($null -eq $dependsOn) {
            $dataDependenciesByName[$name] = @()
            continue
        }
        if ($dependsOn -is [string]) {
            $dependsOn = @($dependsOn)
        }
        if ($dependsOn -isnot [array]) {
            throw "Data entry '$name' dependsOn must be a job name or array of job names."
        }
        foreach ($dependency in @($dependsOn)) {
            if ($dependency -isnot [string] -or [string]::IsNullOrWhiteSpace($dependency)) {
                throw "Data entry '$name' dependsOn must contain only non-empty job names."
            }
            $dependencyText = $dependency.Trim()
            if ($dependencyText -match '^(?i)data:(.+)$') {
                $dataDependencyName = $Matches[1].Trim()
                if ($dataDependencyName -eq '*') {
                    # Collection wildcards are validated by the deployment plan.
                    continue
                }
                if ($dataDependencyName -ieq $name) {
                    throw "Data entry '$name' must not depend on itself."
                }
                if (-not $entriesByName.ContainsKey($dataDependencyName)) {
                    throw "Data entry '$name' depends on unknown job '$dataDependencyName'."
                }
                $resolvedDataDependencies.Add((Get-SetupDataJobName -Entry $entriesByName[$dataDependencyName]))
                continue
            }
            if ($dependencyText -match '^(?i)(phase|solution|module|sharepoint|codeSite|classicSite|cmrApp|hook):') {
                # Non-data deployment dependencies are validated by the deployment plan.
                continue
            }
            if ($dependencyText -ieq $name) {
                throw "Data entry '$name' must not depend on itself."
            }
            if (-not $entriesByName.ContainsKey($dependencyText)) {
                throw "Data entry '$name' depends on unknown job '$dependencyText'."
            }
            $resolvedDataDependencies.Add((Get-SetupDataJobName -Entry $entriesByName[$dependencyText]))
        }
        $dataDependenciesByName[$name] = @($resolvedDataDependencies.ToArray())
    }

    # Reject dependency cycles so the runtime scheduler always has a ready job.
    $remaining = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $names) { $null = $remaining.Add($name) }
    while ($remaining.Count -gt 0) {
        $resolvedAny = $false
        foreach ($name in @($remaining)) {
            $unresolved = @($dataDependenciesByName[$name] | Where-Object { $remaining.Contains($_) })
            if ($unresolved.Count -eq 0) {
                $null = $remaining.Remove($name)
                $resolvedAny = $true
            }
        }
        if (-not $resolvedAny) {
            throw "Data job dependencies contain a cycle involving: $((@($remaining) | Sort-Object) -join ', ')."
        }
    }
}

function ConvertTo-SetupDataCmtBoolean {
    <#
    .SYNOPSIS
        Parses an optional CMT schema Boolean attribute.
    .DESCRIPTION
        CMT stores Booleans as true or false attribute text. Missing and blank values
        mean false. Other values fail with caller context so setup can point at the
        schema entity and attribute that need correction.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory)][string]$Context
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }
    try {
        return [System.Xml.XmlConvert]::ToBoolean($Value.Trim())
    }
    catch {
        throw "$Context has invalid Boolean value '$Value'."
    }
}

function ConvertTo-SetupDataCmtFetchXml {
    <#
    .SYNOPSIS
        Builds data entry FetchXML from a CMT entity filter and field list.
    .DESCRIPTION
        CMT stores either a complete fetch query or bare filter elements inside the
        entity filter element, sometimes escaped as text. This copies the supplied
        query or wraps bare filter content in a fetch for the table. Missing schema
        field attributes are added to the top-level entity so the converted entry
        exports the same columns the CMT schema selected.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$TableName,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Columns,
        [Parameter(Mandatory)][string]$FilterContent
    )

    $fragmentDocument = [System.Xml.XmlDocument]::new()
    $fragmentDocument.XmlResolver = $null
    try {
        $fragmentDocument.LoadXml("<root>$FilterContent</root>")
    }
    catch {
        throw "CMT schema entity '$TableName' has an invalid <filter> element: $($_.Exception.Message)"
    }
    $fragmentRoot = $fragmentDocument.DocumentElement
    $childElements = @($fragmentRoot.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
    if ($childElements.Count -eq 0) {
        throw "CMT schema entity '$TableName' has an empty <filter> element."
    }

    $fetchDocument = [System.Xml.XmlDocument]::new()
    $fetchDocument.XmlResolver = $null
    if ($childElements.Count -eq 1 -and $childElements[0].LocalName -eq 'fetch') {
        $fetchNode = $fetchDocument.ImportNode($childElements[0], $true)
        $null = $fetchDocument.AppendChild($fetchNode)
    }
    else {
        $fetchNode = $fetchDocument.CreateElement('fetch')
        $null = $fetchDocument.AppendChild($fetchNode)
        $entityNode = $fetchDocument.CreateElement('entity')
        $null = $entityNode.SetAttribute('name', $TableName)
        $null = $fetchNode.AppendChild($entityNode)
        $filterNode = $null
        if (@($childElements | Where-Object { $_.LocalName -eq 'condition' }).Count -gt 0) {
            $filterNode = $fetchDocument.CreateElement('filter')
            $null = $entityNode.AppendChild($filterNode)
        }
        foreach ($child in @($fragmentRoot.ChildNodes)) {
            $imported = $fetchDocument.ImportNode($child, $true)
            if ($null -ne $filterNode -and $imported -is [System.Xml.XmlElement] -and $imported.LocalName -eq 'condition') {
                $null = $filterNode.AppendChild($imported)
            }
            else {
                $null = $entityNode.AppendChild($imported)
            }
        }
    }

    $entityNodes = @($fetchNode.ChildNodes | Where-Object {
            $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'entity'
        })
    if ($entityNodes.Count -ne 1) {
        throw "CMT schema entity '$TableName' filter must contain exactly one top-level <entity> element; found $($entityNodes.Count)."
    }
    $queryEntity = $entityNodes[0]
    $queryTableName = ([string]$queryEntity.GetAttribute('name')).Trim()
    if ([string]::IsNullOrWhiteSpace($queryTableName)) {
        $null = $queryEntity.SetAttribute('name', $TableName)
    }
    elseif ($queryTableName -ine $TableName) {
        throw "CMT schema entity '$TableName' filter targets table '$queryTableName' instead."
    }

    $existingAttributes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($attributeNode in @($queryEntity.ChildNodes | Where-Object {
                $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'attribute'
            })) {
        $null = $existingAttributes.Add(([string]$attributeNode.GetAttribute('name')).Trim())
    }
    $firstNonAttributeChild = @($queryEntity.ChildNodes | Where-Object {
            $_.NodeType -ne [System.Xml.XmlNodeType]::Element -or $_.LocalName -ne 'attribute'
        }) | Select-Object -First 1
    foreach ($column in $Columns) {
        if (-not $existingAttributes.Add($column)) {
            continue
        }
        $attributeNode = $fetchDocument.CreateElement('attribute')
        $null = $attributeNode.SetAttribute('name', $column)
        if ($null -ne $firstNonAttributeChild) {
            $null = $queryEntity.InsertBefore($attributeNode, $firstNonAttributeChild)
        }
        else {
            $null = $queryEntity.AppendChild($attributeNode)
        }
    }
    return $fetchDocument.DocumentElement.OuterXml
}

function Read-SetupDataCmtSchemaFile {
    <#
    .SYNOPSIS
        Browses the repository for a CMT schema XML file to convert into data entries.
    .DESCRIPTION
        Uses the shared setup repository file browser in both console and browser
        modes, including refresh and typed relative paths. The selected path must be
        an existing repository file ending in .xml; other files are rejected and the
        browser reopens. Returns the repository-relative path, or null when the user
        goes back.
    .PARAMETER RepositoryRoot
        Repository checkout browsed by setup.
    .PARAMETER RepositoryBranch
        Branch used by the browser's remote refresh action.
    .PARAMETER HelpDocRelativePath
        Documentation path linked from the browser guidance.
    .PARAMETER HelpRef
        Shared repository ref used by the documentation link.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    while ($true) {
        $selection = Read-SetupDeploymentRepositoryPath `
            -RepositoryRoot $RepositoryRoot `
            -Title 'Choose a CMT schema XML file' `
            -RepositoryBranch $RepositoryBranch `
            -RequireFile `
            -UploadExtensions @('.xml') `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef
        if ($null -eq $selection) {
            return $null
        }
        if ([string]::IsNullOrWhiteSpace($selection) -or $selection -notmatch '(?i)\.xml$') {
            Write-Host "Select a CMT schema XML file ending in .xml. '$selection' was not used." -ForegroundColor Yellow
            continue
        }
        return $selection
    }
}

function ConvertFrom-SetupDataCmtSchema {
    <#
    .SYNOPSIS
        Converts a Configuration Migration Tool schema XML into data entries.
    .DESCRIPTION
        Reads a CMT schema file without importing packages or changing record files.
        Each entity becomes a data entry with its selected fields as columns, its
        FetchXML filter as fetchXml, updateCompare fields as matchOn, skipupdate as
        noUpdate and forcecreate as createOnly. Entries follow CMT entityImportOrder
        when supplied. Converted entries set onDelete to none because CMT does not
        track removed records. Relationships and disableplugins cannot be represented
        as data configuration and are returned as warnings for manual review.
    .PARAMETER Path
        Path to the CMT schema XML file.
    .OUTPUTS
        Object with Path, Entries and Warnings.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "CMT schema file not found: '$Path'."
    }
    $schemaText = Get-Content -LiteralPath $Path -Raw
    if ([string]::IsNullOrWhiteSpace($schemaText)) {
        throw "CMT schema file is empty: '$Path'."
    }

    $schemaDocument = [System.Xml.XmlDocument]::new()
    $schemaDocument.XmlResolver = $null
    $stringReader = $null
    $xmlReader = $null
    try {
        $readerSettings = [System.Xml.XmlReaderSettings]::new()
        $readerSettings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $readerSettings.XmlResolver = $null
        $stringReader = [System.IO.StringReader]::new($schemaText)
        $xmlReader = [System.Xml.XmlReader]::Create($stringReader, $readerSettings)
        $schemaDocument.Load($xmlReader)
    }
    catch {
        throw "Could not parse CMT schema '$Path': $($_.Exception.Message)"
    }
    finally {
        if ($null -ne $xmlReader) { $xmlReader.Dispose() }
        if ($null -ne $stringReader) { $stringReader.Dispose() }
    }

    $root = $schemaDocument.DocumentElement
    if ($null -eq $root -or $root.LocalName -ne 'entities') {
        throw "CMT schema '$Path' must have an <entities> root element."
    }

    $entityNodes = @($root.ChildNodes | Where-Object {
            $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'entity'
        })
    if ($entityNodes.Count -eq 0) {
        throw "CMT schema '$Path' contains no <entity> elements."
    }
    $entityByName = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $entityOrder = [System.Collections.Generic.List[string]]::new()
    foreach ($entityNode in $entityNodes) {
        $tableName = ([string]$entityNode.GetAttribute('name')).Trim()
        if ([string]::IsNullOrWhiteSpace($tableName)) {
            throw "CMT schema '$Path' contains an <entity> without a name attribute."
        }
        if ($tableName -notmatch '^[A-Za-z][A-Za-z0-9_]*$') {
            throw "CMT schema entity '$tableName' is not a valid table logical name."
        }
        if ($entityByName.ContainsKey($tableName)) {
            throw "CMT schema '$Path' declares entity '$tableName' more than once."
        }
        $entityByName[$tableName] = $entityNode
        $entityOrder.Add($tableName)
    }

    # CMT uses entityImportOrder to put referenced tables before their dependents.
    $orderedNames = [System.Collections.Generic.List[string]]::new()
    $seenNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $warnings = [System.Collections.Generic.List[string]]::new()
    foreach ($orderNode in @($root.ChildNodes | Where-Object {
                $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'entityImportOrder'
            })) {
        foreach ($nameNode in @($orderNode.ChildNodes | Where-Object {
                    $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'entityName'
                })) {
            $orderedName = $nameNode.InnerText.Trim()
            if ([string]::IsNullOrWhiteSpace($orderedName)) {
                continue
            }
            if (-not $entityByName.ContainsKey($orderedName)) {
                $warnings.Add("entityImportOrder references unknown entity '$orderedName'; it was ignored.")
                continue
            }
            if ($seenNames.Add($orderedName)) {
                $orderedNames.Add($orderedName)
            }
        }
    }
    foreach ($name in $entityOrder) {
        if ($seenNames.Add($name)) {
            $orderedNames.Add($name)
        }
    }

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($tableName in $orderedNames) {
        $entityNode = $entityByName[$tableName]
        $fieldContainer = @($entityNode.ChildNodes | Where-Object {
                $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'fields'
            }) | Select-Object -First 1
        if ($null -eq $fieldContainer) {
            throw "CMT schema entity '$tableName' has no <fields> element."
        }
        $columns = [System.Collections.Generic.List[string]]::new()
        $seenColumns = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $matchOn = [System.Collections.Generic.List[string]]::new()
        foreach ($fieldNode in @($fieldContainer.ChildNodes | Where-Object {
                    $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'field'
                })) {
            $column = ([string]$fieldNode.GetAttribute('name')).Trim()
            if ([string]::IsNullOrWhiteSpace($column)) {
                throw "CMT schema entity '$tableName' contains a <field> without a name attribute."
            }
            if (-not $seenColumns.Add($column)) {
                throw "CMT schema entity '$tableName' declares field '$column' more than once."
            }
            $columns.Add($column)
            if (ConvertTo-SetupDataCmtBoolean -Value ([string]$fieldNode.GetAttribute('updateCompare')) -Context "CMT schema entity '$tableName' field '$column'") {
                $matchOn.Add($column)
            }
        }
        if ($columns.Count -eq 0) {
            throw "CMT schema entity '$tableName' has no <field> elements."
        }

        $entry = [ordered]@{ tableName = $tableName }
        $filterNode = @($entityNode.ChildNodes | Where-Object {
                $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'filter'
            }) | Select-Object -First 1
        $fetchXml = ''
        if ($null -ne $filterNode) {
            $filterChildElements = @($filterNode.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
            $filterContent = if ($filterChildElements.Count -eq 0) {
                $filterNode.InnerText.Trim()
            }
            elseif ($filterChildElements.Count -eq 1 -and $filterChildElements[0].LocalName -eq 'fetch') {
                $filterNode.InnerXml.Trim()
            }
            elseif ($filterNode.Attributes.Count -gt 0 -or @($filterChildElements | Where-Object { $_.LocalName -eq 'condition' }).Count -gt 0) {
                # Keep the CMT filter element and its attributes such as type="and"
                # around direct conditions; omitting it makes the query invalid.
                $filterNode.OuterXml.Trim()
            }
            else {
                $filterNode.InnerXml.Trim()
            }
            if (-not [string]::IsNullOrWhiteSpace($filterContent)) {
                $fetchXml = ConvertTo-SetupDataCmtFetchXml -TableName $tableName -Columns $columns.ToArray() -FilterContent $filterContent
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($fetchXml)) {
            $entry['fetchXml'] = $fetchXml
        }
        else {
            $entry['columns'] = @($columns.ToArray())
        }
        if ($matchOn.Count -gt 0) {
            $entry['matchOn'] = @($matchOn.ToArray())
        }

        $skipUpdate = ConvertTo-SetupDataCmtBoolean -Value ([string]$entityNode.GetAttribute('skipupdate')) -Context "CMT schema entity '$tableName'"
        $forceCreate = ConvertTo-SetupDataCmtBoolean -Value ([string]$entityNode.GetAttribute('forcecreate')) -Context "CMT schema entity '$tableName'"
        if ($skipUpdate -and $forceCreate) {
            $warnings.Add("Entity '$tableName' sets both skipupdate and forcecreate; neither was converted. Choose noUpdate or createOnly manually.")
        }
        elseif ($skipUpdate) {
            $entry['noUpdate'] = $true
        }
        elseif ($forceCreate) {
            $entry['createOnly'] = $true
        }
        if (ConvertTo-SetupDataCmtBoolean -Value ([string]$entityNode.GetAttribute('disableplugins')) -Context "CMT schema entity '$tableName'") {
            $warnings.Add("Entity '$tableName' sets disableplugins; data deployments do not disable plug-ins. Review deployParameters before relying on this conversion.")
        }
        $relationshipCount = 0
        foreach ($relationshipContainer in @($entityNode.ChildNodes | Where-Object {
                    $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'relationships'
                })) {
            $relationshipCount += @($relationshipContainer.ChildNodes | Where-Object {
                    $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'relationship'
                }).Count
        }
        if ($relationshipCount -gt 0) {
            $warnings.Add("Entity '$tableName' declares $relationshipCount relationship(s); data entries do not configure many-to-many relationships. Review lookup columns and dependencies.")
        }
        $entry['onDelete'] = 'none'
        $entries.Add($entry)
    }

    return [pscustomobject]@{
        Path     = $Path
        Entries  = @($entries.ToArray())
        Warnings = @($warnings.ToArray())
    }
}

function ConvertTo-SetupDataEntriesText {
    <#
    .SYNOPSIS
        Serializes data entries as a PowerShell data array expression.
    .DESCRIPTION
        Uses the same setup data literal writer as the rest of alm-config.psd1.
        Scriptblocks are preserved as source text so custom onDelete handlers and
        parameter maps survive a text edit.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Entries = @(),
        [Parameter()][int]$Indent = 0
    )

    return ConvertTo-SetupPowerShellDataLiteral -Value @($Entries) -Indent $Indent
}

function Set-AlmConfigDataInFile {
    <#
    .SYNOPSIS
        Replaces or inserts the data value in an alm-config.psd1 file.
    .DESCRIPTION
        Null Data preserves the existing text. Otherwise the complete data array is
        serialized and replaces only the data value extent, preserving unrelated
        source text and comments outside that value. A missing file requires
        CreateIfMissing and uses TemplatePath when supplied. Parsing errors throw;
        writes are not transactional. Returns whether the text changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update configured data')) { return $false }
    if ($null -eq $Data) { return $false }

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        if (-not $CreateIfMissing) {
            throw "alm-config.psd1 not found: $ConfigPath"
        }
        if (-not [string]::IsNullOrWhiteSpace($TemplatePath) -and (Test-Path -LiteralPath $TemplatePath)) {
            Copy-Item -LiteralPath $TemplatePath -Destination $ConfigPath -Force
        }
        else {
            Set-Content -LiteralPath $ConfigPath -Value "@{`n    data = @()`n}`n" -NoNewline
        }
    }

    $configContent = Get-Content -LiteralPath $ConfigPath -Raw
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($configContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Could not parse existing alm-config.psd1 '$ConfigPath': $($parseErrors[0].Message)"
    }
    $rootHashtable = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.HashtableAst]
    }, $false)
    if (-not $rootHashtable) {
        throw "Could not find the root hashtable in '$ConfigPath'."
    }

    $dataEntry = $rootHashtable.KeyValuePairs | Where-Object {
        $keyText = $_.Item1.Extent.Text.Trim()
        $keyText -in @('data', "'data'", '"data"')
    } | Select-Object -First 1
    $dataLiteral = ConvertTo-SetupDataEntriesText -Entries @($Data) -Indent 4

    if ($dataEntry) {
        $valueExtent = $dataEntry.Item2.Extent
        $updatedContent = $configContent.Substring(0, $valueExtent.StartOffset) + $dataLiteral + $configContent.Substring($valueExtent.EndOffset)
    }
    else {
        $insertOffset = $rootHashtable.Extent.EndOffset - 1
        $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }
        $insertText = "$lineEnding    data = $dataLiteral$lineEnding"
        $updatedContent = $configContent.Substring(0, $insertOffset) + $insertText + $configContent.Substring($insertOffset)
    }

    $hasChanges = ($updatedContent -ne $configContent)
    if ($hasChanges) {
        Set-Content -LiteralPath $ConfigPath -Value $updatedContent -NoNewline
    }
    return $hasChanges
}

function Set-AlmConfigDataJobSettingsInFile {
    <#
    .SYNOPSIS
        Writes dataJobs.maxParallel without rewriting other scheduler settings.
    .DESCRIPTION
        Updates only the maxParallel key inside a root dataJobs hashtable so other
        scheduler keys, comments and unrelated configuration remain. A null MaxParallel
        removes the key so the shared default applies again. A missing dataJobs block or
        a non-hashtable value is replaced. Missing files require CreateIfMissing and use
        TemplatePath when supplied. Unsupported values throw before I/O; writes are not
        transactional. Returns whether the file text changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter()][AllowNull()]$Settings,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update data job scheduling')) { return $false }

    $settingError = Get-SetupDataJobSettingError -Settings $Settings
    if (-not [string]::IsNullOrWhiteSpace($settingError)) {
        throw $settingError
    }
    $maxParallel = Get-OptionalObjectPropertyValue -InputObject $Settings -PropertyName 'MaxParallel'

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        if (-not $CreateIfMissing) {
            throw "alm-config.psd1 not found: $ConfigPath"
        }
        if (-not [string]::IsNullOrWhiteSpace($TemplatePath) -and (Test-Path -LiteralPath $TemplatePath)) {
            Copy-Item -LiteralPath $TemplatePath -Destination $ConfigPath -Force
        }
        else {
            Set-Content -LiteralPath $ConfigPath -Value "@{`n}`n" -NoNewline
        }
    }

    $configContent = Get-Content -LiteralPath $ConfigPath -Raw
    $currentSettings = Get-SetupDataJobSettings -Config (Get-AlmConfigForSetup -ConfigPath $ConfigPath)
    if (
        [string]::IsNullOrWhiteSpace($currentSettings.MaxParallelError) -and
        (Test-SetupDataJobSettingsEqual -Original $currentSettings -Proposed $Settings)
    ) {
        return $false
    }

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($configContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Could not parse existing alm-config.psd1 '$ConfigPath': $($parseErrors[0].Message)"
    }
    $rootHashtable = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.HashtableAst]
        }, $false)
    if (-not $rootHashtable) {
        throw "Could not find the root hashtable in '$ConfigPath'."
    }

    $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }
    $rootIndent = '    '
    if (@($rootHashtable.KeyValuePairs).Count -gt 0) {
        $rootIndent = Get-SetupConfigSourceLineIndent -Content $configContent -Offset $rootHashtable.KeyValuePairs[0].Item1.Extent.StartOffset
        if ($null -eq $rootIndent) { $rootIndent = '    ' }
    }
    $nestedIndent = "$rootIndent    "

    $dataJobsEntry = $rootHashtable.KeyValuePairs | Where-Object {
        $_.Item1.Extent.Text.Trim().Trim("'").Trim('"') -ieq 'dataJobs'
    } | Select-Object -First 1
    $dataJobsHashtable = if ($dataJobsEntry) {
        $dataJobsEntry.Item2.Find({
                param($node)
                $node -is [System.Management.Automation.Language.HashtableAst]
            }, $false)
    }
    else {
        $null
    }
    $maxParallelEntry = if ($dataJobsHashtable) {
        $dataJobsHashtable.KeyValuePairs | Where-Object {
            $_.Item1.Extent.Text.Trim().Trim("'").Trim('"') -ieq 'maxParallel'
        } | Select-Object -First 1
    }
    else {
        $null
    }

    if ($null -eq $maxParallel) {
        if (-not $maxParallelEntry) {
            return $false
        }
        $removal = Get-SetupConfigHashtableEntryRemovalExtent -Content $configContent -Entry $maxParallelEntry
        $updatedContent = $configContent.Substring(0, $removal.StartOffset) + $configContent.Substring($removal.EndOffset)
    }
    elseif (-not $dataJobsHashtable) {
        $dataJobsBlock = "@{$lineEnding${nestedIndent}maxParallel = $maxParallel$lineEnding$rootIndent}"
        if ($dataJobsEntry) {
            $valueExtent = $dataJobsEntry.Item2.Extent
            $updatedContent = $configContent.Substring(0, $valueExtent.StartOffset) + $dataJobsBlock + $configContent.Substring($valueExtent.EndOffset)
        }
        else {
            $insertOffset = $rootHashtable.Extent.EndOffset - 1
            $prefix = if ($insertOffset -gt 0 -and $configContent.Substring(0, $insertOffset).EndsWith($lineEnding)) { '' } else { $lineEnding }
            $insertText = "$prefix$rootIndent dataJobs = $dataJobsBlock$lineEnding"
            $updatedContent = $configContent.Substring(0, $insertOffset) + $insertText + $configContent.Substring($insertOffset)
        }
    }
    elseif ($maxParallelEntry) {
        $valueExtent = $maxParallelEntry.Item2.Extent
        $updatedContent = $configContent.Substring(0, $valueExtent.StartOffset) + [string]$maxParallel + $configContent.Substring($valueExtent.EndOffset)
    }
    else {
        $insertOffset = $dataJobsHashtable.Extent.EndOffset - 1
        $closingLineIndent = Get-SetupConfigSourceLineIndent -Content $configContent -Offset $insertOffset
        if ($null -ne $closingLineIndent) {
            $lineStart = $insertOffset - $closingLineIndent.Length
            $insertText = "${nestedIndent}maxParallel = $maxParallel$lineEnding"
            $updatedContent = $configContent.Substring(0, $lineStart) + $insertText + $configContent.Substring($lineStart)
        }
        else {
            $prefix = if ($insertOffset -gt 0 -and $configContent.Substring(0, $insertOffset).EndsWith($lineEnding)) { '' } else { $lineEnding }
            $insertText = "$prefix${nestedIndent}maxParallel = $maxParallel$lineEnding"
            $updatedContent = $configContent.Substring(0, $insertOffset) + $insertText + $configContent.Substring($insertOffset)
        }
    }

    $hasChanges = ($updatedContent -ne $configContent)
    if ($hasChanges) {
        Set-Content -LiteralPath $ConfigPath -Value $updatedContent -NoNewline
    }
    return $hasChanges
}

function Get-SetupConfigSourceLineIndent {
    <#
    .SYNOPSIS
        Returns the indentation of the line containing an offset.
    .DESCRIPTION
        Returns whitespace when the text before the offset on its line is only
        indentation; returns null when the offset follows other content. Callers use it
        to insert settings at the indentation already used by the surrounding block.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Content,
        [Parameter(Mandatory)][int]$Offset
    )

    $lineStart = $Content.LastIndexOf("`n", [Math]::Max(0, $Offset - 1))
    $lineStart = if ($lineStart -ge 0) { $lineStart + 1 } else { 0 }
    $prefix = $Content.Substring($lineStart, $Offset - $lineStart)
    if ($prefix -match '^[ \t]*$') {
        return $prefix
    }
    return $null
}

function Get-SetupConfigHashtableEntryRemovalExtent {
    <#
    .SYNOPSIS
        Returns the text range that removes one hashtable key/value entry.
    .DESCRIPTION
        Includes the entry's leading indentation, any same-line comment, the separator
        and the line ending so removing a key leaves no blank line or trailing spaces.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Content,
        [Parameter(Mandatory)]$Entry
    )

    $startOffset = $Entry.Item1.Extent.StartOffset
    $lineStart = $Content.LastIndexOf("`n", [Math]::Max(0, $startOffset - 1))
    $lineStart = if ($lineStart -ge 0) { $lineStart + 1 } else { 0 }
    $prefixText = $Content.Substring($lineStart, $startOffset - $lineStart)
    if ($prefixText -match '^[ \t]*$') {
        $startOffset = $lineStart
    }

    $endOffset = $Entry.Item2.Extent.EndOffset
    while ($endOffset -lt $Content.Length -and ($Content[$endOffset] -eq ' ' -or $Content[$endOffset] -eq "`t")) {
        $endOffset++
    }
    if ($endOffset -lt $Content.Length -and $Content[$endOffset] -eq '#') {
        $commentEnd = $Content.IndexOf("`n", $endOffset)
        $endOffset = if ($commentEnd -lt 0) { $Content.Length } else { $commentEnd }
    }
    if ($endOffset -lt $Content.Length -and ($Content[$endOffset] -eq ',' -or $Content[$endOffset] -eq ';')) {
        $endOffset++
    }
    while ($endOffset -lt $Content.Length -and ($Content[$endOffset] -eq ' ' -or $Content[$endOffset] -eq "`t")) {
        $endOffset++
    }
    if ($endOffset -lt $Content.Length -and $Content[$endOffset] -eq "`r") {
        $endOffset++
    }
    if ($endOffset -lt $Content.Length -and $Content[$endOffset] -eq "`n") {
        $endOffset++
    }

    return [pscustomobject]@{
        StartOffset = $startOffset
        EndOffset   = $endOffset
    }
}

function Get-SetupDataConfigSummary {
    <#
    .SYNOPSIS
        Summarises the configured data entries and scheduler limit.
    .DESCRIPTION
        The summary appears on the setup map and preview, so it always reports the
        effective dataJobs.maxParallel value even when no entries are configured yet.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Entries = @(),
        [Parameter()][AllowNull()]$JobSettings
    )

    $jobSettingsText = Get-SetupDataJobSettingsSummary -Settings $JobSettings
    $count = @($Entries).Count
    if ($count -eq 0) {
        return "Not configured; $jobSettingsText"
    }
    if ($count -eq 1) {
        return "1 entry: $(Get-SetupDataEntryLabel -Entry $Entries[0]); $jobSettingsText"
    }
    $firstNames = @($Entries | Select-Object -First 2 | ForEach-Object { Get-SetupDataJobName -Entry $_ })
    return "$count entries: $($firstNames -join ', '); $jobSettingsText"
}

function Get-SetupDataMenuItems {
    <#
    .SYNOPSIS
        Creates selectable entries for configured data jobs, scheduling and adding another job.
    .DESCRIPTION
        Lists each data entry in configuration order, then the Convert a CMT schema
        action, the Advanced settings row that opens the dataJobs scheduler editor, and
        the Add data entry action. Selecting an entry opens its focused editor; Convert
        converts a CMT schema file into data entries; Add starts the add flow.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns selectable menu items for the configured data entries collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Entries = @(),
        [Parameter()][AllowNull()]$JobSettings
    )

    $menuItems = @()
    foreach ($entry in @($Entries)) {
        if ($null -eq $entry) {
            continue
        }

        $menuItems += [pscustomobject]@{
            Label  = Get-SetupDataEntryLabel -Entry $entry
            Depth  = 1
            Icon   = 'data'
            Target = [pscustomobject]@{
                Kind  = 'DataEntry'
                Label = Get-SetupDataEntryLabel -Entry $entry
            }
        }
    }

    $menuItems += [pscustomobject]@{
        Label  = 'Convert a CMT schema'
        Depth  = 1
        Icon   = 'file'
        Target = [pscustomobject]@{
            Kind = 'ConvertCmtSchema'
        }
    }
    $menuItems += [pscustomobject]@{
        Label  = "Advanced settings - $(Get-SetupDataJobSettingsSummary -Settings $JobSettings)"
        Depth  = 1
        Icon   = 'settings'
        Target = [pscustomobject]@{
            Kind = 'DataAdvancedSettings'
        }
    }
    $menuItems += [pscustomobject]@{
        Label  = 'Add a data entry'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{
            Kind = 'AddDataEntry'
        }
    }
    return @($menuItems)
}

function Get-SetupDataRemovalLabel {
    param($Entry)

    $onDelete = Get-SetupDataValue -Entry $Entry -Name 'onDelete'
    if ($onDelete -is [scriptblock]) {
        return 'Custom'
    }
    switch ([string]$onDelete) {
        'deactivate' { return 'Deactivate' }
        'none' { return 'Keep' }
        default { return 'Delete' }
    }
}

function Get-SetupDataDependencyLabel {
    param($Entry)

    $dependsOn = Get-SetupDataValue -Entry $Entry -Name 'dependsOn'
    if ($null -eq $dependsOn) {
        return 'Previous entries'
    }
    $names = @($dependsOn)
    if ($names.Count -eq 0) {
        return 'Independent'
    }
    return ($names -join ', ')
}

function Show-SetupDataEntriesTable {
    <#
    .SYNOPSIS
        Displays configured data jobs in a standalone summary table.
    .DESCRIPTION
        Renders job name, table, folder, removal behavior and dependencies for callers
        that need a separate summary. The interactive editor uses a selectable menu table.
    #>
    [CmdletBinding()]
    param([Parameter()][AllowEmptyCollection()][object[]]$Entries = @())

    Initialize-SpectreConsole
    $items = @($Entries)
    if ($items.Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[grey]No data entries configured yet.[/]')
        return
    }

    $table = New-SpectreTable -Columns @('Job', 'Table', 'Folder', 'Removal', 'Depends on')
    foreach ($entry in $items) {
        Add-SpectreTableRow -Table $table -Cells @(
            (Get-SetupDataJobName -Entry $entry)
            (Get-SetupDataTableName -Entry $entry)
            (Get-SetupDataEntryPath -Entry $entry)
            (Get-SetupDataRemovalLabel -Entry $entry)
            (Get-SetupDataDependencyLabel -Entry $entry)
        )
    }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Read-SetupDataDeletionMode {
    param(
        $ExistingEntry,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $existingOnDelete = Get-SetupDataValue -Entry $ExistingEntry -Name 'onDelete'
    if ($existingOnDelete -is [scriptblock]) {
        Write-Host 'This entry uses a custom onDelete scriptblock. Choosing a standard mode replaces it only if you save an edit.' -ForegroundColor DarkGray
    }
    $onDeleteItems = @(
        'Delete removed target records (default)'
        'Deactivate removed target records'
        'Keep deletion markers without processing'
    )
    if ($existingOnDelete -is [scriptblock]) {
        $onDeleteItems += 'Keep the current custom scriptblock'
    }
    $onDeleteSelection = Select-FromMenu `
        -Title "Removed records for '$Name'" `
        -Items $onDeleteItems `
        -PromptGuidanceLines @(
            'Delete uses Remove-DataverseRecord -IfExists.',
            'Deactivate applies deleteState (statecode = 1 by default) with Set-DataverseRecord -NoCreate.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $onDeleteSelection) { return $null }
    return @('delete', 'deactivate', 'none', 'custom')[$onDeleteSelection]
}

function Read-SetupDataQueryMode {
    param(
        $Entry,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $hasFetchXml = -not [string]::IsNullOrWhiteSpace([string](Get-SetupDataValue -Entry $Entry -Name 'fetchXml'))
    $items = if ($hasFetchXml) {
        @(
            'Keep the current FetchXML query'
            'Edit the FetchXML query'
            'Use columns and filters instead'
        )
    }
    else {
        @(
            'Use columns and filters (default)'
            'Use a FetchXML query'
        )
    }
    $selection = Select-FromMenu `
        -Title 'Query for this data entry' `
        -Items $items `
        -PromptGuidanceLines @(
            'FetchXML supports linked entities, complex filter groups and ordering.',
            'FetchXML replaces columns, filters and ordering for this entry; it cannot be combined with them.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection) { return $null }
    if ($hasFetchXml) {
        return @('keep', 'edit', 'simple')[$selection]
    }
    return @('simple', 'fetch')[$selection]
}

function Read-SetupDataFetchXml {
    param(
        [Parameter()][AllowEmptyString()][string]$ExistingFetchXml = '',
        [Parameter(Mandatory)][string]$TableName,
        [Parameter()][scriptblock]$ValidateFetchXml,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $currentValue = $ExistingFetchXml
    while ($true) {
        $fetchXml = Read-MultilineText `
            -Prompt 'FetchXML query' `
            -DefaultValue $currentValue `
            -AllowEmpty `
            -PromptGuidanceLines @(
                'Paste a FetchXML query with exactly one top-level entity.',
                'Setup executes the query to validate it when a DEV environment is available.',
                'Enter only a period to remove the query and use columns and filters.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        $fetchXml = $fetchXml.Trim()
        if ([string]::IsNullOrWhiteSpace($fetchXml)) {
            return ''
        }

        $validationError = $null
        $structuralError = $false
        try {
            $inferredTableName = Get-SetupDataFetchXmlTableName -FetchXml $fetchXml
            if ($inferredTableName -ine $TableName) {
                $structuralError = $true
                throw "The FetchXML entity '$inferredTableName' does not match the selected table '$TableName'."
            }
        }
        catch {
            $structuralError = $true
            $validationError = $_.Exception.Message
        }

        if ([string]::IsNullOrWhiteSpace($validationError)) {
            if ($null -ne $ValidateFetchXml) {
                try {
                    & $ValidateFetchXml $fetchXml
                }
                catch {
                    $validationError = $_.Exception.Message
                }
            }
            else {
                Write-Host 'FetchXML was not executed because no DEV environment is available. EXPORT will validate it.' -ForegroundColor Yellow
            }
        }

        if ([string]::IsNullOrWhiteSpace($validationError)) {
            return $fetchXml
        }

        Write-Host "FetchXML validation failed: $validationError" -ForegroundColor Red
        if ($structuralError) {
            $currentValue = $fetchXml
            continue
        }
        $nextAction = Select-FromMenu `
            -Title 'FetchXML validation failed' `
            -Items @(
                'Edit FetchXML again'
                'Continue with this FetchXML'
            ) `
            -PromptGuidanceLines @(
                "Validation error: $validationError",
                'Continuing keeps the query for EXPORT or DEPLOY, where it will fail again unless the environment changes.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $nextAction -or $nextAction -eq 0) {
            $currentValue = $fetchXml
            continue
        }
        return $fetchXml
    }
}

function Read-SetupDataEntryText {
    param(
        $Entry,
        [Parameter()][AllowEmptyCollection()][object[]]$OtherEntries = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    Show-SetupFilePreview -Path 'Selected data entry' -Content (ConvertTo-SetupPowerShellDataLiteral -Value $Entry)
    $text = Read-TextWithDefault `
        -Prompt 'Advanced editing' `
        -AllowEmpty `
        -PromptGuidanceLines @(
            "Enter one PowerShell hashtable expression for this entry, for example @{ tableName = 'queue'; fetchXml = '<fetch>...</fetch>' }.",
            'See the data configuration documentation for FetchXML, filters, advanced cmdlet parameters and deletion scriptblocks.',
            'Press Enter alone to keep the current entry.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ([string]::IsNullOrWhiteSpace($text)) {
        return $null
    }
    $replacementEntries = @(ConvertFrom-SetupDataText -Text "@($text)" -OtherEntries $OtherEntries)
    if ($replacementEntries.Count -ne 1) {
        throw 'Enter exactly one hashtable entry.'
    }
    return $replacementEntries[0]
}

function Read-SetupDataTableChoice {
    param(
        [Parameter()][AllowEmptyString()][string]$ExistingTableName = '',
        [Parameter()][AllowEmptyCollection()][object[]]$AvailableTables = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $tableChoices = @(
        foreach ($availableTable in @($AvailableTables)) {
            $logicalName = if ($availableTable -is [string]) {
                $availableTable
            }
            else {
                [string](Get-OptionalObjectPropertyValue -InputObject $availableTable -PropertyName 'LogicalName')
            }
            if ([string]::IsNullOrWhiteSpace($logicalName)) {
                continue
            }
            $displayName = if ($availableTable -is [string]) {
                $availableTable
            }
            else {
                [string](Get-OptionalObjectPropertyValue -InputObject $availableTable -PropertyName 'DisplayName')
            }
            [pscustomobject]@{
                LogicalName = $logicalName.Trim()
                DisplayName = $displayName
            }
        }
    )

    $tableName = ''
    if ($tableChoices.Count -gt 0) {
        # Editing keeps the current table at the top of the searchable list.
        if (-not [string]::IsNullOrWhiteSpace($ExistingTableName)) {
            $currentChoice = @($tableChoices | Where-Object { $_.LogicalName -ieq $ExistingTableName })
            $otherChoices = @($tableChoices | Where-Object { $_.LogicalName -ine $ExistingTableName })
            $tableChoices = @($currentChoice) + @($otherChoices)
        }
        $tableLabels = @(
            foreach ($choice in $tableChoices) {
                $label = Get-SetupDataTableLabel -Table $choice
                if (-not [string]::IsNullOrWhiteSpace($ExistingTableName) -and $choice.LogicalName -ieq $ExistingTableName) {
                    $label += ' (current)'
                }
                $label
            }
        )
        $tableLabels += 'Type a table logical name...'
        $tableSelection = Select-FromMenu `
            -Title 'Table logical name' `
            -Items $tableLabels `
            -PromptGuidanceLines @(
                'Choose the Dataverse table to export and deploy.',
                'Search narrows the list. Choose the last option when the table is not in this environment.',
                'Entries are deployed in dependency order after their dependencies complete.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $tableSelection) {
            return $null
        }
        if ($tableSelection -lt $tableChoices.Count) {
            $tableName = [string]$tableChoices[$tableSelection].LogicalName
        }
    }

    if ([string]::IsNullOrWhiteSpace($tableName)) {
        $tableName = Read-TextWithDefault `
            -Prompt 'Table logical name (for example contoso_setting)' `
            -DefaultValue $ExistingTableName `
            -PromptGuidanceLines @(
                'Use the Dataverse table logical name, not the display name.',
                'The environment table list was unavailable or the table was not listed.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
    }
    $tableName = $tableName.Trim()
    if ($tableName -notmatch '^[A-Za-z][A-Za-z0-9_]*$') {
        throw "Table logical name '$tableName' is not valid. Use letters, digits and underscores, starting with a letter."
    }
    return $tableName
}

function Read-SetupDataJobName {
    param(
        $ExistingEntry,
        [Parameter(Mandatory)][string]$TableName,
        [Parameter()][AllowEmptyCollection()][object[]]$OtherEntries = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $existingName = [string](Get-SetupDataValue -Entry $ExistingEntry -Name 'name')
    $defaultName = if (-not [string]::IsNullOrWhiteSpace($existingName)) { $existingName } else { $TableName }
    while ($true) {
        $name = Read-TextWithDefault `
            -Prompt 'Dependency name (unique across data entries; defaults to the table name)' `
            -DefaultValue $defaultName `
            -PromptGuidanceLines @(
                'Other entries use this name in dependsOn.',
                'Set a distinct name when multiple entries use the same table.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        $name = $name.Trim()
        $duplicate = @($OtherEntries | Where-Object { (Get-SetupDataJobName -Entry $_) -ieq $name }).Count -gt 0
        if (-not $duplicate) {
            return $name
        }
        Write-Host "Another data entry already uses the name '$name'. Choose a different name." -ForegroundColor Yellow
    }
}

function Read-SetupDataFolder {
    param(
        $ExistingEntry,
        [Parameter(Mandatory)][string]$TableName,
        [Parameter()][AllowEmptyCollection()][object[]]$OtherEntries = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $defaultPath = "data/$TableName"
    $existingPath = [string](Get-SetupDataValue -Entry $ExistingEntry -Name 'path')
    $pathDefault = if (-not [string]::IsNullOrWhiteSpace($existingPath)) { $existingPath } else { $defaultPath }
    while ($true) {
        $path = Read-TextWithDefault `
            -Prompt 'Folder path for the JSON records (relative to the repository root)' `
            -DefaultValue $pathDefault `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        $normalizedPath = $path.Trim().Replace('\', '/').TrimEnd('/')
        if ($normalizedPath.StartsWith('/') -or $normalizedPath -match '^[A-Za-z]:' -or @($normalizedPath.Split('/') | Where-Object { $_ -in @('', '.', '..') }).Count -gt 0) {
            Write-Host "Enter a relative folder path without '.' or '..' segments." -ForegroundColor Yellow
            continue
        }
        $duplicate = @($OtherEntries | Where-Object { (Get-SetupDataEntryPath -Entry $_) -ieq $normalizedPath }).Count -gt 0
        if ($duplicate) {
            Write-Host "Another data entry already uses the folder '$normalizedPath'. Choose a different folder." -ForegroundColor Yellow
            continue
        }
        return $normalizedPath
    }
}

function Read-SetupDataColumn {
    param(
        $ExistingEntry,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $existingColumns = Get-SetupDataValue -Entry $ExistingEntry -Name 'columns'
    $columnsDefault = @($existingColumns) -join ', '
    $columnsText = Read-TextWithDefault `
        -Prompt 'Columns to export (comma-separated; blank exports all non-system columns)' `
        -DefaultValue $columnsDefault `
        -AllowEmpty `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ([string]::IsNullOrWhiteSpace($columnsText)) {
        return @()
    }
    return @($columnsText.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Read-SetupDataNaturalKey {
    param(
        $ExistingEntry,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $existingIdProperties = Get-SetupDataValue -Entry $ExistingEntry -Name 'idProperties'
    $idDefault = if (@($existingIdProperties).Count -gt 0) { @($existingIdProperties) -join ', ' } else { 'Id' }
    $idText = Read-TextWithDefault `
        -Prompt 'Natural-key columns for file names and target matching (comma-separated; blank uses the primary Id)' `
        -DefaultValue $idDefault `
        -AllowEmpty `
        -PromptGuidanceLines @(
            'Use a natural key when record IDs differ between environments.',
            'When matchOn is not set explicitly, deployment matches target records on these columns.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ([string]::IsNullOrWhiteSpace($idText) -or $idText -ieq 'Id') {
        return @()
    }
    return @($idText.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Read-SetupDataDependency {
    param(
        $ExistingEntry,
        [Parameter(Mandatory)][string]$EffectiveName,
        [Parameter()][AllowEmptyCollection()][object[]]$OtherEntries = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $dependsOnValue = Get-SetupDataValue -Entry $ExistingEntry -Name 'dependsOn'
    $dependsOnDefault = if ($null -eq $dependsOnValue) {
        ''
    }
    elseif (@($dependsOnValue).Count -eq 0) {
        'none'
    }
    else {
        @($dependsOnValue) -join ', '
    }
    while ($true) {
        $dependsOnText = Read-TextWithDefault `
            -Prompt "Depends on (comma-separated step IDs or phase:<name>; blank uses defaults; type 'none' for no dependencies)" `
            -DefaultValue $dependsOnDefault `
            -AllowEmpty `
            -PromptGuidanceLines @(
                'Use data:<name>, module:<path>, sharepoint:<name>, codeSite:<path>, classicSite:<name>, cmrApp:<key>, hook:<name>, solution:<name>, solution:*, phase:<name> or collection wildcards such as data:*.',
                'Data job names without a prefix remain valid; jobs without dependsOn keep the default serial chain.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ([string]::IsNullOrWhiteSpace($dependsOnText)) {
            return [pscustomobject]@{ Provided = $false; Names = @() }
        }
        if ($dependsOnText.Trim() -ieq 'none') {
            return [pscustomobject]@{ Provided = $true; Names = @() }
        }
        $dependencies = @($dependsOnText.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $unknown = @($dependencies | Where-Object {
                # Keep the candidate dependency in its own variable: $_ changes
                # inside the nested Where-Object and cannot name the entry.
                $dependencyName = $_
                if ($dependencyName -match '^(?i)(phase|solution|module|data|sharepoint|codeSite|classicSite|cmrApp|hook):') { return $false }
                if ($dependencyName -ieq $EffectiveName) { return $true }
                $null -eq ($OtherEntries | Where-Object { (Get-SetupDataJobName -Entry $_) -ieq $dependencyName } | Select-Object -First 1)
            })
        if ($unknown.Count -gt 0) {
            Write-Host "Unknown or self dependency: $($unknown -join ', '). Enter another data entry name or a qualified step reference such as phase:solutionsStaged." -ForegroundColor Yellow
            continue
        }
        return [pscustomobject]@{ Provided = $true; Names = $dependencies }
    }
}

function ConvertFrom-SetupDataPowerShellValue {
    <#
    .SYNOPSIS
        Parses a typed PowerShell data value without executing it.
    .DESCRIPTION
        Wraps the text in a temporary data file so Import-PowerShellDataFile supplies
        hashtables, arrays, scriptblocks and literals. Scriptblocks come back as data
        values and are never invoked here.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param([Parameter()][AllowEmptyString()][string]$Text = '')

    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    return ConvertFrom-AlmSetupPowerShellDataValue -Text $Text
}

function Format-SetupDataFieldValue {
    # Formats a configured entry value for a menu row.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Value)

    if ($null -eq $Value) { return 'not set' }
    if ($Value -is [bool]) { return $(if ($Value) { '$true' } else { '$false' }) }
    if ($Value -is [scriptblock]) { return 'custom scriptblock' }
    if ($Value -is [System.Collections.IList] -and $Value -isnot [string]) {
        if ($Value.Count -eq 0) { return 'none' }
        return (@($Value | ForEach-Object { Format-SetupDataFieldValue -Value $_ }) -join ', ')
    }
    if ($Value -is [System.Collections.IDictionary]) {
        if ($Value.Count -eq 0) { return 'none' }
        return (@($Value.Keys | ForEach-Object { "$_=$($Value[$_])" }) -join '; ')
    }
    return [string]$Value
}

function Read-SetupDataStringListField {
    # Reads a comma-separated list into a string array; blank removes the property.
    [CmdletBinding()]
    [OutputType([string[]], [object[]])]
    param(
        [Parameter()][AllowNull()]$Entry,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Label,
        [Parameter()][string[]]$Guidance = @()
    )

    $existing = Get-SetupDataValue -Entry $Entry -Name $Name
    $defaultText = if ($null -eq $existing -or @($existing).Count -eq 0) { '' } else { @($existing) -join ', ' }
    $value = Read-TextWithDefault `
        -Prompt "$Label (comma-separated; enter --remove-- to remove the setting)" `
        -DefaultValue $defaultText `
        -AllowEmpty `
        -PromptGuidanceLines (@($Guidance) + @('Enter --remove-- to remove the override.'))
    if ($null -eq $value -or [string]::IsNullOrWhiteSpace($value) -or $value.Trim() -ieq '--remove--') { return @() }
    return @($value.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Read-SetupDataBooleanField {
    <#
    .SYNOPSIS
        Reads a tri-state Boolean field and reports which state was chosen.
    .DESCRIPTION
        Returns a record with Provided=$false when the setting should inherit its
        runtime default, otherwise Provided=$true and Value as the chosen Boolean.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()]$Entry,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Label,
        [Parameter()][string]$Description = ''
    )

    $existing = Get-SetupDataValue -Entry $Entry -Name $Name
    $currentText = if ($null -eq $existing) { 'not set' } else { Format-SetupDataFieldValue -Value $existing }
    $items = @(
        "${Label}: use the default"
        "${Label}: " + '$true'
        "${Label}: " + '$false'
    )
    $selection = Select-FromMenu `
        -Title "$Label (current: $currentText)" `
        -Items $items `
        -PromptGuidanceLines @(
            $(if ([string]::IsNullOrWhiteSpace($Description)) { 'Leave the setting unset to keep the runtime default.' } else { $Description })
        )
    if ($null -eq $selection) { return $null }
    switch ($selection) {
        0 { return [pscustomobject]@{ Provided = $false; Value = $null } }
        1 { return [pscustomobject]@{ Provided = $true; Value = $true } }
        default { return [pscustomobject]@{ Provided = $true; Value = $false } }
    }
}

function Read-SetupDataDataValueField {
    <#
    .SYNOPSIS
        Reads one PowerShell data value for an advanced data entry field.
    .DESCRIPTION
        The current value is prefilled as a data literal. Blank input removes the
        property. Invalid data keeps the previous value and returns a status that lets
        the caller continue the menu.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()]$Entry,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][string]$TypeDescription,
        [Parameter()][string[]]$Guidance = @()
    )

    $existing = Get-SetupDataValue -Entry $Entry -Name $Name
    $defaultText = if ($null -eq $existing) { '' } else { ConvertTo-SetupPowerShellDataLiteral -Value $existing }
    $text = Read-MultilineText `
        -Prompt "$Label (PowerShell data value)" `
        -DefaultValue $defaultText `
        -AllowEmpty `
        -PromptGuidanceLines (@(
                "Enter $TypeDescription. Enter --remove-- on the first line to remove the setting."
            ) + @($Guidance))
    if ($null -eq $text) { return [pscustomobject]@{ Changed = $false; Remove = $false; Value = $null } }
    $trimmed = $text.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed -ieq '--remove--') {
        return [pscustomobject]@{ Changed = $true; Remove = $true; Value = $null }
    }
    try {
        $value = ConvertFrom-SetupDataPowerShellValue -Text $trimmed
    }
    catch {
        Write-Host "The value could not be read as PowerShell data: $($_.Exception.Message) The setting was not changed." -ForegroundColor Yellow
        return [pscustomobject]@{ Changed = $false; Remove = $false; Value = $null }
    }
    return [pscustomobject]@{ Changed = $true; Remove = $false; Value = $value }
}

function Invoke-SetupDataAdvancedFieldEditor {
    <#
    .SYNOPSIS
        Edits advanced query, matching, deletion and cmdlet parameter fields.
    .DESCRIPTION
        Read-only form fields show each current value with a direct edit action. Typed
        fields validate before replacing the value, and --remove-- removes an override.
        Nested arrays and hashtables use
        PowerShell data text so a fallback match set or grouped filter remains possible
        without the raw whole-entry editor. Scriptblock values are parsed as data and
        are never executed. Returns the edited entry when the user chooses Done or
        cancels the nested menu.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        $Entry,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $result = $Entry
    while ($true) {
        $hasFetchXml = -not [string]::IsNullOrWhiteSpace([string](Get-SetupDataValue -Entry $result -Name 'fetchXml'))
        $onDelete = Get-SetupDataValue -Entry $result -Name 'onDelete'
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()

        if (-not $hasFetchXml) {
            $items.Add("Excluded columns: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'excludeColumns'))"); $actions.Add('excludeColumns')
            $items.Add("Filter values: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'filterValues'))"); $actions.Add('filterValues')
            $items.Add("Exclude filter values: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'excludeFilterValues'))"); $actions.Add('excludeFilterValues')
            $items.Add("Exclude filters use OR: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'excludeFilterOr'))"); $actions.Add('excludeFilterOr')
            $items.Add("Active records only: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'activeOnly'))"); $actions.Add('activeOnly')
            $items.Add("Order by: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'orderBy'))"); $actions.Add('orderBy')
            $items.Add("Top records: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'top'))"); $actions.Add('top')
        }
        $items.Add("Target matching (matchOn): $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'matchOn'))"); $actions.Add('matchOn')
        $items.Add("Lookup columns: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'lookupColumns'))"); $actions.Add('lookupColumns')
        $items.Add("Ignore properties: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'ignoreProperties'))"); $actions.Add('ignoreProperties')
        $items.Add("No-update columns: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'noUpdateColumns'))"); $actions.Add('noUpdateColumns')
        $items.Add("Create/update behavior: noCreate=$(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'noCreate')), noUpdate=$(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'noUpdate')), createOnly=$(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'createOnly')), upsert=$(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'upsert'))"); $actions.Add('writeBehavior')
        if ($onDelete -eq 'deactivate') {
            $items.Add("Deactivation state: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'deleteState'))"); $actions.Add('deleteState')
        }
        $items.Add("Custom deletion scriptblock: $(if ($onDelete -is [scriptblock]) { 'configured' } else { 'not set' })"); $actions.Add('customDelete')
        $items.Add("Export parameter overrides: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'exportParameters'))"); $actions.Add('exportParameters')
        $items.Add("Deploy parameter overrides: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'deployParameters'))"); $actions.Add('deployParameters')
        $items.Add("Delete parameter overrides: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'deleteParameters'))"); $actions.Add('deleteParameters')
        $fieldCount = $items.Count
        $items.Add('Done'); $actions.Add('Done')

        $selection = Select-FromMenu `
            -Title 'Advanced data entry fields' `
            -Items $items.ToArray() `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Fields'
                    StartIndex = 0
                    ItemCount = $fieldCount
                    IsAction = $false
                    Layout = 'Form'
                    Columns = @('Field', 'Value')
                    Rows = @(
                        foreach ($fieldIndex in 0..($fieldCount - 1)) {
                            $separator = $items[$fieldIndex].IndexOf(':')
                            [pscustomobject]@{
                                Cells = @(
                                    $items[$fieldIndex].Substring(0, $separator)
                                    $items[$fieldIndex].Substring($separator + 1).Trim()
                                )
                            }
                        }
                    )
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = $fieldCount; ItemCount = 1; IsAction = $true }
            ) `
            -PromptGuidanceLines @(
                'Export fields apply only to column-and-filter queries; FetchXML controls its own query.'
                'Match and lookup settings determine how existing target records are found.'
                'Scriptblocks are trusted deployment code. Setup parses them as data and never runs them.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $result }

        $action = $actions[$selection]
        switch ($action) {
            'excludeColumns' {
                $values = @(Read-SetupDataStringListField -Entry $result -Name 'excludeColumns' -Label 'Excluded columns' -Guidance @('Do not combine excluded columns with an explicit columns list.'))
                if ($values.Count -eq 0) { $result.Remove('excludeColumns') } else { $result['excludeColumns'] = @($values) }
            }
            'filterValues' {
                $field = Read-SetupDataDataValueField -Entry $result -Name 'filterValues' -Label 'Filter values' -TypeDescription 'a hashtable or array of hashtables for Get-DataverseRecord -FilterValues' -Guidance @("Example: @(@{ 'contoso_name:Like' = 'App.%' })")
                if ($field.Changed) {
                    if ($field.Remove) { $result.Remove('filterValues') }
                    elseif ($field.Value -is [System.Collections.IDictionary] -or ($field.Value -is [System.Collections.IEnumerable] -and $field.Value -isnot [string])) { $result['filterValues'] = $field.Value }
                    else { Write-Host 'Filter values must be a hashtable or an array of hashtables. The setting was not changed.' -ForegroundColor Yellow }
                }
            }
            'excludeFilterValues' {
                $field = Read-SetupDataDataValueField -Entry $result -Name 'excludeFilterValues' -Label 'Exclude filter values' -TypeDescription 'a hashtable or array of hashtables for Get-DataverseRecord -ExcludeFilterValues'
                if ($field.Changed) {
                    if ($field.Remove) { $result.Remove('excludeFilterValues') }
                    elseif ($field.Value -is [System.Collections.IDictionary] -or ($field.Value -is [System.Collections.IEnumerable] -and $field.Value -isnot [string])) { $result['excludeFilterValues'] = $field.Value }
                    else { Write-Host 'Exclude filter values must be a hashtable or an array of hashtables. The setting was not changed.' -ForegroundColor Yellow }
                }
            }
            'excludeFilterOr' {
                $boolean = Read-SetupDataBooleanField -Entry $result -Name 'excludeFilterOr' -Label 'Exclude filters use OR' -Description 'The default combines exclude filters with AND.'
                if ($null -ne $boolean) {
                    if ($boolean.Provided) { $result['excludeFilterOr'] = [bool]$boolean.Value } else { $result.Remove('excludeFilterOr') }
                }
            }
            'activeOnly' {
                $boolean = Read-SetupDataBooleanField -Entry $result -Name 'activeOnly' -Label 'Active records only' -Description 'The default exports active and inactive records.'
                if ($null -ne $boolean) {
                    if ($boolean.Provided) { $result['activeOnly'] = [bool]$boolean.Value } else { $result.Remove('activeOnly') }
                }
            }
            'orderBy' {
                $values = @(Read-SetupDataStringListField -Entry $result -Name 'orderBy' -Label 'Order by' -Guidance @('Append - to a column name to sort descending.'))
                if ($values.Count -eq 0) { $result.Remove('orderBy') } else { $result['orderBy'] = @($values) }
            }
            'top' {
                $existingTop = Get-SetupDataValue -Entry $result -Name 'top'
                $value = Read-TextWithDefault `
                    -Prompt "Top records (current: $(if ($null -eq $existingTop) { 'not set' } else { $existingTop }))" `
                    -DefaultValue ([string]$existingTop) `
                    -AllowEmpty `
                    -PromptGuidanceLines @('Enter a positive whole number, or --remove-- to remove the limit.')
                if ($null -ne $value) {
                    if ([string]::IsNullOrWhiteSpace($value) -or $value.Trim() -ieq '--remove--') { $result.Remove('top') }
                    else {
                        $parsedTop = 0
                        if ([int]::TryParse($value.Trim(), [ref]$parsedTop) -and $parsedTop -gt 0) { $result['top'] = $parsedTop }
                        else { Write-Host "'$value' is not a positive whole number. The setting was not changed." -ForegroundColor Yellow }
                    }
                }
            }
            'matchOn' {
                $field = Read-SetupDataDataValueField -Entry $result -Name 'matchOn' -Label 'Target matching columns' -TypeDescription 'a column name, an array of column names, or nested arrays of fallback match sets' -Guidance @("Example: @('contoso_name') or @(@('emailaddress1'), @('firstname', 'lastname'))")
                if ($field.Changed) {
                    if ($field.Remove) { $result.Remove('matchOn') }
                    elseif ($field.Value -is [string] -or ($field.Value -is [System.Collections.IEnumerable] -and $field.Value -isnot [System.Collections.IDictionary])) { $result['matchOn'] = $field.Value }
                    else { Write-Host 'Target matching must be a column name or an array of column names or match sets. The setting was not changed.' -ForegroundColor Yellow }
                }
            }
            'lookupColumns' {
                $field = Read-SetupDataDataValueField -Entry $result -Name 'lookupColumns' -Label 'Lookup columns' -TypeDescription 'a hashtable of target lookup columns to referred-table columns' -Guidance @("Example: @{ 'contoso_categoryid' = 'contoso_categoryid' }")
                if ($field.Changed) {
                    if ($field.Remove) { $result.Remove('lookupColumns') }
                    elseif ($field.Value -is [System.Collections.IDictionary]) { $result['lookupColumns'] = $field.Value }
                    else { Write-Host 'Lookup columns must be a hashtable. The setting was not changed.' -ForegroundColor Yellow }
                }
            }
            'ignoreProperties' {
                $values = @(Read-SetupDataStringListField -Entry $result -Name 'ignoreProperties' -Label 'Ignore properties' -Guidance @('Use it to break circular lookup assignments, then set those lookups in a later entry.'))
                if ($values.Count -eq 0) { $result.Remove('ignoreProperties') } else { $result['ignoreProperties'] = @($values) }
            }
            'noUpdateColumns' {
                $values = @(Read-SetupDataStringListField -Entry $result -Name 'noUpdateColumns' -Label 'No-update columns' -Guidance @('These columns are written on create but not on update.'))
                if ($values.Count -eq 0) { $result.Remove('noUpdateColumns') } else { $result['noUpdateColumns'] = @($values) }
            }
            'writeBehavior' {
                $behaviorItems = @(
                    "No create: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'noCreate'))"
                    "No update: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'noUpdate'))"
                    "Create only: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'createOnly'))"
                    "Alternate-key upsert: $(Format-SetupDataFieldValue -Value (Get-SetupDataValue -Entry $result -Name 'upsert'))"
                    'Done'
                )
                $behaviorActions = @('noCreate', 'noUpdate', 'createOnly', 'upsert', 'Done')
                $behaviorSelection = Select-FromMenu -Title 'Create and update behavior' -Items $behaviorItems -ActionItems @('Done') -ActionSectionTitle '---'
                if ($null -eq $behaviorSelection -or $behaviorActions[$behaviorSelection] -eq 'Done') { continue }
                $behaviorName = $behaviorActions[$behaviorSelection]
                $boolean = Read-SetupDataBooleanField -Entry $result -Name $behaviorName -Label $behaviorItems[$behaviorSelection].Split(':')[0] -Description 'Leave unset to use the runtime default.'
                if ($null -ne $boolean) {
                    if ($boolean.Provided) { $result[$behaviorName] = [bool]$boolean.Value } else { $result.Remove($behaviorName) }
                    if ($behaviorName -eq 'upsert' -and $boolean.Provided -and $boolean.Value) {
                        Write-Host 'upsert requires a single alternate-key match set and cannot be combined with noCreate, noUpdate or createOnly.' -ForegroundColor Yellow
                    }
                }
            }
            'deleteState' {
                $state = Get-SetupDataValue -Entry $result -Name 'deleteState'
                $stateMap = [ordered]@{}
                if ($state -is [System.Collections.IDictionary]) {
                    foreach ($key in $state.Keys) { $stateMap[[string]$key] = $state[$key] }
                }
                if (-not $stateMap.Contains('statecode')) { $stateMap['statecode'] = 1 }
                $stateCodeText = Read-TextWithDefault -Prompt 'Deactivation statecode' -DefaultValue ([string]$stateMap['statecode']) -PromptGuidanceLines @('statecode 1 is inactive. Use 2 for active state when the status requires it.')
                if ($null -eq $stateCodeText) { continue }
                $parsedStateCode = 0
                if (-not [int]::TryParse($stateCodeText, [ref]$parsedStateCode)) {
                    Write-Host "'$stateCodeText' is not a whole number. The deletion state was not changed." -ForegroundColor Yellow
                    continue
                }
                $stateMap['statecode'] = $parsedStateCode
                $statusCodeDefault = [string](Get-OptionalObjectPropertyValue -InputObject $stateMap -PropertyName 'statuscode')
                $statusCodeText = Read-TextWithDefault -Prompt 'Deactivation statuscode (optional)' -DefaultValue $statusCodeDefault -AllowEmpty -PromptGuidanceLines @('Use the status name or numeric value accepted by the target environment. Enter --remove-- to omit it.')
                if ($null -eq $statusCodeText) { continue }
                if ([string]::IsNullOrWhiteSpace($statusCodeText) -or $statusCodeText.Trim() -ieq '--remove--') { $stateMap.Remove('statuscode') } else { $stateMap['statuscode'] = $statusCodeText.Trim() }
                $result['deleteState'] = $stateMap
            }
            'customDelete' {
                $existingScript = Get-SetupDataValue -Entry $result -Name 'onDelete'
                $currentText = if ($existingScript -is [scriptblock]) { $existingScript.ToString() } else { '' }
                $text = Read-MultilineText `
                    -Prompt 'Custom onDelete scriptblock' `
                    -DefaultValue $currentText `
                    -AllowEmpty `
                    -PromptGuidanceLines @(
                        'Enter a scriptblock that receives ($Records, $Entry, $Context).'
                        'Enter --remove-- on the first line to remove the custom handler and use the default delete behavior.'
                        'A custom handler disables parallel deletion so it can use the shared context.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $text) { continue }
                $trimmed = $text.Trim()
                if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed -ieq '--remove--') {
                    $result.Remove('onDelete')
                    $result.Remove('deleteState')
                    continue
                }
                try {
                    $parsedScript = ConvertFrom-SetupDataPowerShellValue -Text $trimmed
                }
                catch {
                    Write-Host "The scriptblock could not be read as PowerShell data: $($_.Exception.Message) The setting was not changed." -ForegroundColor Yellow
                    continue
                }
                if ($parsedScript -isnot [scriptblock]) {
                    Write-Host 'Enter one scriptblock, for example { param($Records, $Entry, $Context) ... }.' -ForegroundColor Yellow
                    continue
                }
                $result['onDelete'] = $parsedScript
                $result.Remove('deleteState')
            }
            { $_ -in @('exportParameters', 'deployParameters', 'deleteParameters') } {
                $field = Read-SetupDataDataValueField -Entry $result -Name $action -Label "$($action.Substring(0,1).ToUpperInvariant())$($action.Substring(1))" -TypeDescription 'a hashtable of extra cmdlet parameters' -Guidance @('Reserved keys are supplied by the pipeline and cannot be overridden.')
                if ($field.Changed) {
                    if ($field.Remove) { $result.Remove($action) }
                    elseif ($field.Value -is [System.Collections.IDictionary]) { $result[$action] = $field.Value }
                    else { Write-Host "$action must be a hashtable of cmdlet parameters. The setting was not changed." -ForegroundColor Yellow }
                }
            }
            'Done' {
                try {
                    Test-SetupDataEntry -Entries @($result)
                    return $result
                }
                catch {
                    Write-Host "$($_.Exception.Message) Fix the advanced fields before continuing." -ForegroundColor Yellow
                }
            }
        }
    }
}

function Get-SetupDataEntrySummaryValue {
    param($Entry)

    $tableName = try { Get-SetupDataTableName -Entry $Entry } catch { '<invalid>' }
    $jobName = try { Get-SetupDataJobName -Entry $Entry } catch { '<invalid>' }
    $folder = try { Get-SetupDataEntryPath -Entry $Entry } catch { '<invalid>' }
    $hasFetchXml = -not [string]::IsNullOrWhiteSpace([string](Get-SetupDataValue -Entry $Entry -Name 'fetchXml'))
    $columns = if ($hasFetchXml) {
        'Controlled by FetchXML'
    }
    else {
        $configuredColumns = Get-SetupDataValue -Entry $Entry -Name 'columns'
        $columnNames = @()
        if ($null -ne $configuredColumns) {
            $columnNames = @($configuredColumns)
        }
        if ($columnNames.Count -gt 0) { $columnNames -join ', ' } else { 'All non-system columns' }
    }
    $configuredIdProperties = Get-SetupDataValue -Entry $Entry -Name 'idProperties'
    $idProperties = @()
    if ($null -ne $configuredIdProperties) {
        $idProperties = @($configuredIdProperties)
    }
    $naturalKey = if ($idProperties.Count -gt 0) { $idProperties -join ', ' } else { 'Id' }

    return [ordered]@{
        'Table' = $(if ([string]::IsNullOrWhiteSpace($tableName)) { '<not set>' } else { $tableName })
        'Query' = $(if ($hasFetchXml) { 'FetchXML' } else { 'Columns and filters' })
        'Dependency name' = $(if ([string]::IsNullOrWhiteSpace($jobName)) { '<not set>' } else { $jobName })
        'Folder' = $(if ([string]::IsNullOrWhiteSpace($folder)) { '<not set>' } else { $folder })
        'Columns' = $columns
        'Natural key' = $naturalKey
        'Removed records' = Get-SetupDataRemovalLabel -Entry $Entry
        'Depends on' = Get-SetupDataDependencyLabel -Entry $Entry
    }
}

function Read-SetupDataEntry {
    <#
    .SYNOPSIS
        Edits one data entry through a field submenu.
    .DESCRIPTION
        Shows a summary of the current entry and a menu for each editable part:
        table, query or FetchXML, dependency name, folder, columns, natural key,
        removal behavior, dependencies, typed advanced fields and advanced PowerShell
        editing. New entries
        prompt for a table first. The menu returns to the summary after each field so
        the configuration stays visible. Returning null cancels.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter()][AllowNull()]$ExistingEntry,
        [Parameter()][AllowEmptyCollection()][object[]]$OtherEntries = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$AvailableTables = @(),
        [Parameter()][scriptblock]$ValidateFetchXml,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $entry = if ($null -ne $ExistingEntry) { Copy-SetupDataValue -Value $ExistingEntry } else { @{} }
    # dependsOn may name another data job, so the editor validates the entry with
    # its siblings. A caller that also passes the original entry must not make it
    # look duplicated; compare by reference before adding the current entry.
    $siblingEntries = @(
        foreach ($otherEntry in @($OtherEntries)) {
            if ([object]::ReferenceEquals($otherEntry, $ExistingEntry)) { continue }
            $otherEntry
        }
    )
    $getValidationEntries = {
        param($CurrentEntry)
        @($siblingEntries | Where-Object { -not [object]::ReferenceEquals($_, $CurrentEntry) }) + @($CurrentEntry)
    }
    $isNewEntry = $null -eq $ExistingEntry
    if ($isNewEntry -and [string]::IsNullOrWhiteSpace([string](Get-SetupDataValue -Entry $entry -Name 'tableName')) -and
        [string]::IsNullOrWhiteSpace([string](Get-SetupDataValue -Entry $entry -Name 'fetchXml'))) {
        $tableName = Read-SetupDataTableChoice `
            -ExistingTableName '' `
            -AvailableTables $AvailableTables `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef
        if ($null -eq $tableName) {
            return $null
        }
        $entry['tableName'] = $tableName
    }

    while ($true) {
        Write-Section `
            -Message 'Configure data entry' `
            -GuidanceLines @(
                'Current values appear in read-only fields; choose Edit beside a value to change it.',
                'Use Advanced query, matching and deletion fields for typed filters and deployment options.'
                'Use Advanced editing for FetchXML or the whole entry as PowerShell text.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef

        $hasFetchXml = -not [string]::IsNullOrWhiteSpace([string](Get-SetupDataValue -Entry $entry -Name 'fetchXml'))
        $summaryValues = Get-SetupDataEntrySummaryValue -Entry $entry
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $formRows = [System.Collections.Generic.List[object]]::new()
        $items.Add("Table: $($summaryValues['Table'])"); $actions.Add([pscustomobject]@{ Kind = 'Table' }); $formRows.Add([pscustomobject]@{ Cells = @('Table', $summaryValues['Table']) })
        $items.Add("Query: $($summaryValues['Query'])"); $actions.Add([pscustomobject]@{ Kind = 'Query' }); $formRows.Add([pscustomobject]@{ Cells = @('Query', $summaryValues['Query']) })
        $items.Add("Dependency name: $($summaryValues['Dependency name'])"); $actions.Add([pscustomobject]@{ Kind = 'Name' }); $formRows.Add([pscustomobject]@{ Cells = @('Dependency name', $summaryValues['Dependency name']) })
        $items.Add("Folder: $($summaryValues['Folder'])"); $actions.Add([pscustomobject]@{ Kind = 'Folder' }); $formRows.Add([pscustomobject]@{ Cells = @('Folder', $summaryValues['Folder']) })
        if (-not $hasFetchXml) {
            $items.Add("Columns: $($summaryValues['Columns'])"); $actions.Add([pscustomobject]@{ Kind = 'Columns' }); $formRows.Add([pscustomobject]@{ Cells = @('Columns', $summaryValues['Columns']) })
        }
        $items.Add("Natural key: $($summaryValues['Natural key'])"); $actions.Add([pscustomobject]@{ Kind = 'NaturalKey' }); $formRows.Add([pscustomobject]@{ Cells = @('Natural key', $summaryValues['Natural key']) })
        $items.Add("Removed records: $($summaryValues['Removed records'])"); $actions.Add([pscustomobject]@{ Kind = 'Removal' }); $formRows.Add([pscustomobject]@{ Cells = @('Removed records', $summaryValues['Removed records']) })
        $items.Add("Dependencies: $($summaryValues['Depends on'])"); $actions.Add([pscustomobject]@{ Kind = 'Dependencies' }); $formRows.Add([pscustomobject]@{ Cells = @('Dependencies', $summaryValues['Depends on']) })
        $fieldCount = $items.Count
        $advancedFieldNames = @('excludeColumns', 'filterValues', 'excludeFilterValues', 'excludeFilterOr', 'activeOnly', 'orderBy', 'top',
            'matchOn', 'lookupColumns', 'ignoreProperties', 'noUpdateColumns', 'noCreate', 'noUpdate', 'createOnly', 'upsert',
            'deleteState', 'exportParameters', 'deployParameters', 'deleteParameters')
        $advancedFieldCount = @($advancedFieldNames | Where-Object { $null -ne (Get-SetupDataValue -Entry $entry -Name $_) }).Count
        if ($entry.Contains('onDelete') -and $entry['onDelete'] -is [scriptblock]) { $advancedFieldCount++ }
        $items.Add("Advanced query, matching and deletion fields: $(if ($advancedFieldCount -eq 0) { 'none set' } else { "$advancedFieldCount set" })")
        $actions.Add([pscustomobject]@{ Kind = 'AdvancedFields' })
        $items.Add('Advanced editing (PowerShell text)'); $actions.Add([pscustomobject]@{ Kind = 'Advanced' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections = @(
            [pscustomobject]@{
                Title = 'Entry fields'
                StartIndex = 0
                ItemCount = $fieldCount
                IsAction = $false
                Layout = 'Form'
                Columns = @('Field', 'Value')
                Rows = @($formRows.ToArray())
            }
            [pscustomobject]@{
                Title = 'More options'
                StartIndex = $fieldCount
                ItemCount = 3
                IsAction = $true
            }
        )

        $selection = Select-FromMenu `
            -Title 'What do you want to change?' `
            -Items $items.ToArray() `
            -MenuSections $menuSections `
            -PreserveExistingContent `
            -SkipPromptGuidance
        if ($null -eq $selection) {
            return $null
        }

        switch ($actions[$selection].Kind) {
            'Table' {
                $tableName = Read-SetupDataTableChoice `
                    -ExistingTableName ([string](Get-SetupDataValue -Entry $entry -Name 'tableName')) `
                    -AvailableTables $AvailableTables `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -eq $tableName) { continue }
                if ($hasFetchXml) {
                    $inferredTableName = try { Get-SetupDataFetchXmlTableName -FetchXml ([string](Get-SetupDataValue -Entry $entry -Name 'fetchXml')) } catch { '' }
                    if ($inferredTableName -ine $tableName) {
                        Write-Host "The FetchXML query targets '$inferredTableName'. Edit Query or FetchXML before changing the table." -ForegroundColor Yellow
                        continue
                    }
                }
                $entry['tableName'] = $tableName
            }
            'Query' {
                $queryMode = Read-SetupDataQueryMode -Entry $entry -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -eq $queryMode -or $queryMode -eq 'keep') { continue }
                if ($queryMode -eq 'simple') {
                    $entry.Remove('fetchXml')
                    continue
                }
                $tableName = try { Get-SetupDataTableName -Entry $entry } catch { '' }
                if ([string]::IsNullOrWhiteSpace($tableName)) {
                    Write-Host 'Choose the table before adding a FetchXML query.' -ForegroundColor Yellow
                    continue
                }
                $fetchXml = Read-SetupDataFetchXml `
                    -ExistingFetchXml ([string](Get-SetupDataValue -Entry $entry -Name 'fetchXml')) `
                    -TableName $tableName `
                    -ValidateFetchXml $ValidateFetchXml `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -eq $fetchXml) { continue }
                if ([string]::IsNullOrWhiteSpace($fetchXml)) {
                    $entry.Remove('fetchXml')
                }
                else {
                    $entry['fetchXml'] = $fetchXml
                    foreach ($incompatibleProperty in @('columns', 'excludeColumns', 'filterValues', 'excludeFilterValues', 'excludeFilterOr', 'activeOnly', 'orderBy', 'top')) {
                        $entry.Remove($incompatibleProperty)
                    }
                }
            }
            'Name' {
                $tableName = try { Get-SetupDataTableName -Entry $entry } catch { '' }
                if ([string]::IsNullOrWhiteSpace($tableName)) {
                    Write-Host 'Choose the table first.' -ForegroundColor Yellow
                    continue
                }
                $name = Read-SetupDataJobName -ExistingEntry $entry -TableName $tableName -OtherEntries $OtherEntries -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($name -ieq $tableName) { $entry.Remove('name') } else { $entry['name'] = $name }
            }
            'Folder' {
                $tableName = try { Get-SetupDataTableName -Entry $entry } catch { '' }
                if ([string]::IsNullOrWhiteSpace($tableName)) {
                    Write-Host 'Choose the table first.' -ForegroundColor Yellow
                    continue
                }
                $path = Read-SetupDataFolder -ExistingEntry $entry -TableName $tableName -OtherEntries $OtherEntries -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($path -ieq "data/$tableName") { $entry.Remove('path') } else { $entry['path'] = $path }
            }
            'Columns' {
                $columns = @(Read-SetupDataColumn -ExistingEntry $entry -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef)
                if ($columns.Count -eq 0) { $entry.Remove('columns') } else { $entry['columns'] = @($columns) }
            }
            'NaturalKey' {
                $idProperties = @(Read-SetupDataNaturalKey -ExistingEntry $entry -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef)
                if ($idProperties.Count -eq 0) { $entry.Remove('idProperties') } else { $entry['idProperties'] = @($idProperties) }
            }
            'Removal' {
                $effectiveName = try { Get-SetupDataJobName -Entry $entry } catch { '' }
                if ([string]::IsNullOrWhiteSpace($effectiveName)) { $effectiveName = '<not set>' }
                $deletionMode = Read-SetupDataDeletionMode -ExistingEntry $entry -Name $effectiveName -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -eq $deletionMode) { continue }
                switch ($deletionMode) {
                    'delete' { $entry.Remove('onDelete'); $entry.Remove('deleteState') }
                    'deactivate' {
                        $entry['onDelete'] = 'deactivate'
                        if ($null -eq (Get-SetupDataValue -Entry $entry -Name 'deleteState')) {
                            $entry['deleteState'] = @{ statecode = 1 }
                        }
                    }
                    'none' { $entry['onDelete'] = 'none'; $entry.Remove('deleteState') }
                    'custom' { }
                }
            }
            'Dependencies' {
                $effectiveName = try { Get-SetupDataJobName -Entry $entry } catch { '' }
                if ([string]::IsNullOrWhiteSpace($effectiveName)) {
                    Write-Host 'Set the table or dependency name first.' -ForegroundColor Yellow
                    continue
                }
                $dependencies = Read-SetupDataDependency -ExistingEntry $entry -EffectiveName $effectiveName -OtherEntries $OtherEntries -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if (-not $dependencies.Provided) {
                    $entry.Remove('dependsOn')
                }
                else {
                    $entry['dependsOn'] = @($dependencies.Names)
                }
            }
            'AdvancedFields' {
                $entry = Invoke-SetupDataAdvancedFieldEditor -Entry $entry -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
            }
            'Advanced' {
                try {
                    $replacement = Read-SetupDataEntryText -Entry $entry -OtherEntries $siblingEntries -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                    if ($null -eq $replacement) { continue }
                    Test-SetupDataEntry -Entries (& $getValidationEntries $replacement)
                    $replacementFetchXml = [string](Get-SetupDataValue -Entry $replacement -Name 'fetchXml')
                    if (-not [string]::IsNullOrWhiteSpace($replacementFetchXml) -and $null -ne $ValidateFetchXml) {
                        try {
                            & $ValidateFetchXml $replacementFetchXml
                        }
                        catch {
                            $validationError = $_.Exception.Message
                            Write-Host "FetchXML validation failed: $validationError" -ForegroundColor Red
                            $nextAction = Select-FromMenu `
                                -Title 'FetchXML validation failed' `
                                -Items @(
                                    'Edit the entry again'
                                    'Continue with this entry'
                                ) `
                                -PromptGuidanceLines @(
                                    "Validation error: $validationError",
                                    'Continuing keeps the query for EXPORT or DEPLOY, where it will fail again unless the environment changes.'
                                ) `
                                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                                -PromptGuidanceRef $HelpRef
                            if ($null -eq $nextAction -or $nextAction -eq 0) {
                                continue
                            }
                        }
                    }
                    $entry = $replacement
                }
                catch {
                    Write-Host "The advanced value was not accepted: $($_.Exception.Message)" -ForegroundColor Red
                }
            }
            'Done' {
                try {
                    Test-SetupDataEntry -Entries (& $getValidationEntries $entry)
                    return $entry
                }
                catch {
                    Write-Host "Fix the data entry before continuing: $($_.Exception.Message)" -ForegroundColor Red
                }
            }
        }
    }
}

function Select-SetupDataEntryIndex {
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Entries = @(),
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    return Select-FromMenu `
        -Title $Title `
        -Items @($Entries | ForEach-Object { Get-SetupDataEntryLabel -Entry $_ }) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
}

function Show-SetupDataEntryText {
    param($Entry)

    $label = Get-SetupDataEntryLabel -Entry $Entry
    Show-SetupFilePreview -Path "Data entry '$label'" -Content (ConvertTo-SetupPowerShellDataLiteral -Value $Entry)
    Wait-ForUserAcknowledgement `
        -Message "Choose Advanced editing from the data entry menu to change FetchXML, filters, custom parameters, a deletion scriptblock or other advanced values. See the data configuration documentation for examples. You can also edit alm-config.psd1 after applying." `
        -ContinueLabel 'Continue'
}

function Read-SetupDataJobMaxParallel {
    <#
    .SYNOPSIS
        Prompts for the maximum number of concurrent configuration data jobs.
    .DESCRIPTION
        Accepts an integer from 1 to 8 and rejects other values without changing the
        setting. Blank input keeps the current effective value. Returns null when the
        user goes back. The guidance explains that concurrency applies only where
        dependsOn separates jobs and that 1 forces sequential processing.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter()][AllowNull()]$Settings,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $effectiveMaxParallel = Get-SetupDataJobEffectiveMaxParallel -Settings $Settings
    while ($true) {
        $value = Read-TextWithDefault `
            -Prompt 'Maximum concurrent data jobs (1 through 8)' `
            -DefaultValue ([string]$effectiveMaxParallel) `
            -PromptGuidanceLines @(
                'Concurrent jobs require dependsOn names that allow them to run independently; without dependsOn each job waits for the entry before it and the plan stays serial.'
                'Set 1 to force sequential data job processing.'
                'The limit applies to every configuration data job and is shared by EXPORT, BUILD and DEPLOY.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $value) {
            return $null
        }

        $parsedValue = 0
        if (
            [int]::TryParse($value, [ref]$parsedValue) -and
            $parsedValue -ge $script:SetupDataJobMinMaxParallel -and
            $parsedValue -le $script:SetupDataJobMaxMaxParallel
        ) {
            return $parsedValue
        }
        Write-Host "'$value' is not a whole number from 1 to 8. The setting was not changed." -ForegroundColor Yellow
    }
}

function Invoke-SetupDataAdvancedSettingsEditor {
    <#
    .SYNOPSIS
        Edits the scheduling settings shared by every configuration data job.
    .DESCRIPTION
        Edits dataJobs.maxParallel with the current value in a read-only form. Removing an
        explicit override restores the shipped default. The result stays in memory;
        the caller writes it with the rest of setup. Returns the edited settings and
        whether they differ from the values the editor opened, or null when cancelled.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Edits the shared data job scheduling settings.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()]$Settings,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $original = Copy-SetupDataJobSettings -Settings $Settings
    $current = Copy-SetupDataJobSettings -Settings $Settings

    while ($true) {
        Write-Section `
            -Message 'Configure data scheduling' `
            -GuidanceLines @(
                'These settings apply to every configuration data job in EXPORT, BUILD and DEPLOY.',
                'Jobs run concurrently only where dependsOn permits; maxParallel = 1 keeps processing sequential.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $items.Add("Max parallel data jobs: $(Get-SetupDataJobSettingsValueLabel -Settings $current)")
        $actions.Add([pscustomobject]@{ Kind = 'MaxParallel' })
        $fieldCount = $items.Count
        $actionStartIndex = $items.Count
        if ($null -ne (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'MaxParallel')) {
            $items.Add("Use the shared default ($($script:SetupDataJobDefaultMaxParallel) concurrent jobs)")
            $actions.Add([pscustomobject]@{ Kind = 'Reset' })
        }
        $items.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })

        $selection = Select-FromMenu `
            -Title 'Data scheduling settings' `
            -Items $items.ToArray() `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Scheduling'
                    StartIndex = 0
                    ItemCount = $fieldCount
                    IsAction = $false
                    Layout = 'Form'
                    Columns = @('Setting', 'Value')
                    Rows = @([pscustomobject]@{
                            Cells = @('Max parallel data jobs', (Get-SetupDataJobSettingsValueLabel -Settings $current))
                        })
                }
                [pscustomobject]@{
                    Title = 'More options'
                    StartIndex = $actionStartIndex
                    ItemCount = $items.Count - $actionStartIndex
                    IsAction = $true
                }
            ) `
            -PromptGuidanceLines @(
                'maxParallel limits concurrent jobs only when dependsOn lets independent jobs overlap.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) {
            return $null
        }

        switch ($actions[$selection].Kind) {
            'MaxParallel' {
                $value = Read-SetupDataJobMaxParallel `
                    -Settings $current `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -ne $value) {
                    $current.MaxParallel = $value
                    $current.MaxParallelRaw = $value
                    $current.MaxParallelError = ''
                }
            }
            'Reset' {
                $current.MaxParallel = $null
                $current.MaxParallelRaw = $null
                $current.MaxParallelError = ''
            }
            'Done' {
                return [pscustomobject]@{
                    Settings = $current
                    Changed  = -not (Test-SetupDataJobSettingsEqual -Original $original -Proposed $current)
                }
            }
        }
    }
}

function Invoke-SetupDataConfigurationEditor {
    <#
    .SYNOPSIS
        Edits the declarative data entries for guided setup.
    .DESCRIPTION
        Provides add/edit/remove actions for the common options, conversion of a
        Configuration Migration Tool schema into data entries, per-entry text editing
        for advanced properties (FetchXML, filters, custom parameters and scriptblocks),
        and the Advanced settings menu for dataJobs.maxParallel. Conversion changes only
        the data entries and leaves packages and record files untouched. The current jobs
        table is shown above the menu. Returns the edited entries, scheduler settings,
        and whether either changed; returns null when the user cancels the whole editor.
        The caller persists entries and scheduler settings only when EntriesChanged or
        JobSettingsChanged is true.
    .PARAMETER AvailableTables
        Environment table metadata used by the table menu. Empty falls back to a
        typed logical name so the editor still works when metadata is unavailable.
    .PARAMETER ValidateFetchXml
        Optional callback that executes a FetchXML query against the DEV environment.
        The FetchXML editor shows its error and lets the user edit again or continue.
    .PARAMETER JobSettings
        The dataJobs scheduler settings the editor opens. Null starts from the shared
        defaults. The returned JobSettings reflects the edited state even when invalid
        committed values are retained for the apply-time error.
    .PARAMETER RepositoryRoot
        Repository checkout used by the CMT schema file browser. Empty resolves relative
        paths from the current location.
    .PARAMETER RepositoryBranch
        Branch used by the repository browser's remote refresh action.
    .PARAMETER InitialEditTarget
        A data menu subitem target. AddDataEntry starts the add flow; DataEntry opens
        the entry with the matching Label; ConvertCmtSchema starts the CMT schema
        conversion; DataAdvancedSettings opens the data scheduling editor. After that
        focused action the editor returns its result instead of showing its own menu, so
        a step subitem is a one-click action from the setup map.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Entries = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$AvailableTables = @(),
        [Parameter()][scriptblock]$ValidateFetchXml,
        [Parameter()][AllowNull()]$JobSettings,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef,
        [Parameter()][AllowEmptyString()][string]$RepositoryRoot = '',
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter()][AllowNull()][object]$InitialEditTarget
    )

    $current = @($Entries | ForEach-Object { Copy-SetupDataValue -Value $_ })
    $currentJobSettings = Copy-SetupDataJobSettings -Settings $JobSettings
    $entriesChanged = $false
    $jobSettingsChanged = $false
    $pendingTarget = $InitialEditTarget

    while ($true) {
        $focusedAction = ''
        $focusedEntryIndex = -1
        if ($null -ne $pendingTarget) {
            $targetKind = [string](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'Kind')
            if ($targetKind -eq 'AddDataEntry') {
                $focusedAction = 'Add'
            }
            elseif ($targetKind -eq 'ConvertCmtSchema') {
                $focusedAction = 'Convert'
            }
            elseif ($targetKind -eq 'DataAdvancedSettings') {
                $focusedAction = 'Advanced'
            }
            elseif ($targetKind -eq 'DataEntry') {
                $targetLabel = [string](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'Label')
                for ($entryIndex = 0; $entryIndex -lt $current.Count; $entryIndex++) {
                    if ((Get-SetupDataEntryLabel -Entry $current[$entryIndex]) -eq $targetLabel) {
                        $focusedEntryIndex = $entryIndex
                        $focusedAction = 'Edit'
                        break
                    }
                }
            }
            $pendingTarget = $null
        }

        Write-Section `
            -Message 'Configure configuration data' `
            -GuidanceLines @(
                'Configuration records are exported to JSON folders and deployed with your solutions.',
                'Select an entry to edit, remove, move, view or edit as PowerShell text.',
                'Use the per-entry text actions for FetchXML, filters, custom parameters or deletion scriptblocks.',
                'Convert a CMT schema adds data entries from Configuration Migration Tool schema XML; record files are not changed.',
                'Advanced settings control dataJobs.maxParallel, the concurrency limit shared by every job.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $entryRows = [System.Collections.Generic.List[object]]::new()
        $items.Add('Add a data entry')
        $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Convert a CMT schema')
        $actions.Add([pscustomobject]@{ Kind = 'Convert' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'Add'
                StartIndex = 0
                ItemCount  = 2
                IsAction   = $true
            })
        $entryStartIndex = $items.Count
        for ($entryIndex = 0; $entryIndex -lt $current.Count; $entryIndex++) {
            $entry = $current[$entryIndex]
            $entryLabel = Get-SetupDataEntryLabel -Entry $entry
            $items.Add("$entryLabel | removal: $(Get-SetupDataRemovalLabel -Entry $entry) | depends on: $(Get-SetupDataDependencyLabel -Entry $entry)")
            $actions.Add([pscustomobject]@{ Kind = 'Entry'; Index = $entryIndex; Label = $entryLabel })
            $entryRows.Add([pscustomobject]@{
                    Cells = @(
                        (Get-SetupDataJobName -Entry $entry)
                        (Get-SetupDataTableName -Entry $entry)
                        (Get-SetupDataEntryPath -Entry $entry)
                        (Get-SetupDataRemovalLabel -Entry $entry)
                        (Get-SetupDataDependencyLabel -Entry $entry)
                    )
                    Actions = @(
                        [pscustomobject]@{ Name = 'Remove' }
                        [pscustomobject]@{ Name = 'MoveUp'; Disabled = ($entryIndex -eq 0) }
                        [pscustomobject]@{ Name = 'MoveDown'; Disabled = ($entryIndex -eq ($current.Count - 1)) }
                    )
                })
        }
        if ($current.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Configured data entries'
                    StartIndex = $entryStartIndex
                    ItemCount  = $current.Count
                    IsAction   = $false
                    Columns    = @('Job', 'Table', 'Folder', 'Removal', 'Depends on')
                    Rows       = $entryRows.ToArray()
                })
        }
        $moreOptionsStartIndex = $items.Count
        $items.Add("Advanced settings - $(Get-SetupDataJobSettingsSummary -Settings $currentJobSettings)")
        $actions.Add([pscustomobject]@{ Kind = 'Advanced' })
        $items.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = 2
                IsAction   = $true
            })

        $selection = $null
        $selectedEntryIndex = $focusedEntryIndex
        if (-not [string]::IsNullOrWhiteSpace($focusedAction)) {
            $action = $focusedAction
        }
        else {
            $selection = Select-FromMenu `
                -Title 'Configure configuration data' `
                -Items $items.ToArray() `
                -MenuSections $menuSections.ToArray() `
                -PreserveExistingContent `
                -SkipPromptGuidance
            if ($null -eq $selection) {
                return $null
            }

            $rowAction = Get-SetupMenuRowAction -Selection $selection
            if ($null -ne $rowAction) {
                $selectedMenuAction = $actions[$rowAction.Index]
                if ($selectedMenuAction.Kind -ne 'Entry') {
                    throw 'A configuration data table action did not target a configured entry.'
                }
                $selectedEntryIndex = [int]$selectedMenuAction.Index
                $action = $rowAction.Action
            }
            else {
                $selectedMenuAction = $actions[$selection]
                $action = $selectedMenuAction.Kind
                if ($action -eq 'Entry') {
                    $selectedEntryIndex = [int]$selectedMenuAction.Index
                    $entryActionItems = @('Edit entry', 'Remove entry')
                    $entryActionNames = @('Edit', 'Remove')
                    if ($selectedEntryIndex -gt 0) {
                        $entryActionItems += 'Move entry up'
                        $entryActionNames += 'MoveUp'
                    }
                    if ($selectedEntryIndex -lt ($current.Count - 1)) {
                        $entryActionItems += 'Move entry down'
                        $entryActionNames += 'MoveDown'
                    }
                    $entryActionItems += @(
                        'Move entry'
                        'Show entry as text'
                        'Advanced editing (PowerShell text)'
                    )
                    $entryActionNames += @('Move', 'ShowEntry', 'EditEntry')
                    $entryAction = Select-FromMenu `
                        -Title "Manage data entry '$($selectedMenuAction.Label)'" `
                        -Items $entryActionItems `
                        -PromptGuidanceLines @('Choose an action for this configured data entry.')
                    if ($null -eq $entryAction) { continue }
                    $action = $entryActionNames[$entryAction]
                }
            }
        }
        switch ($action) {
            'Add' {
                $newEntry = Read-SetupDataEntry `
                    -ExistingEntry $null `
                    -OtherEntries @($current) `
                    -AvailableTables $AvailableTables `
                    -ValidateFetchXml $ValidateFetchXml `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -ne $newEntry) {
                    $candidate = @($current) + @($newEntry)
                    try {
                        Test-SetupDataEntry -Entries $candidate
                        $current = $candidate
                        $entriesChanged = $true
                    }
                    catch {
                        Write-Host "The data entry was not added: $($_.Exception.Message)" -ForegroundColor Red
                    }
                }
            }
            'Convert' {
                $schemaRoot = if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot)) {
                    $RepositoryRoot
                }
                else {
                    (Get-Location).Path
                }
                $schemaSelection = Read-SetupDataCmtSchemaFile `
                    -RepositoryRoot $schemaRoot `
                    -RepositoryBranch $RepositoryBranch `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -eq $schemaSelection) {
                    continue
                }
                try {
                    $schemaPath = Join-Path $schemaRoot $schemaSelection
                    $conversion = ConvertFrom-SetupDataCmtSchema -Path $schemaPath
                    $existingTables = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                    foreach ($entry in @($current)) {
                        $null = $existingTables.Add((Get-SetupDataTableName -Entry $entry))
                    }
                    $convertedEntries = [System.Collections.Generic.List[object]]::new()
                    $skippedTables = [System.Collections.Generic.List[string]]::new()
                    foreach ($convertedEntry in @($conversion.Entries)) {
                        $tableName = Get-SetupDataTableName -Entry $convertedEntry
                        if (-not $existingTables.Add($tableName)) {
                            $skippedTables.Add($tableName)
                            continue
                        }
                        $convertedEntries.Add($convertedEntry)
                    }
                    if ($convertedEntries.Count -eq 0) {
                        Write-Host 'No data entries were added because every table in the CMT schema is already configured.' -ForegroundColor Yellow
                        continue
                    }
                    $candidate = @($current) + @($convertedEntries.ToArray())
                    Test-SetupDataEntry -Entries $candidate
                    $current = $candidate
                    $entriesChanged = $true
                    Write-Host "Converted $($convertedEntries.Count) data entries from CMT schema '$schemaSelection'. Review them in the table; record files were not changed."
                    if ($skippedTables.Count -gt 0) {
                        Write-Host "Skipped tables already configured: $($skippedTables -join ', ')." -ForegroundColor Yellow
                    }
                    foreach ($conversionWarning in @($conversion.Warnings)) {
                        Write-Host "CMT conversion warning: $conversionWarning" -ForegroundColor Yellow
                    }
                }
                catch {
                    Write-Host "The CMT schema was not converted: $($_.Exception.Message)" -ForegroundColor Red
                }
            }
            'Edit' {
                $entryIndex = $selectedEntryIndex
                if ($entryIndex -lt 0) {
                    $entryIndex = Select-SetupDataEntryIndex `
                        -Entries @($current) `
                        -Title 'Select the data entry to edit' `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                    if ($null -eq $entryIndex) { continue }
                }
                $otherEntries = @($current | Where-Object { $_ -ne $current[$entryIndex] })
                $editedEntry = Read-SetupDataEntry `
                    -ExistingEntry $current[$entryIndex] `
                    -OtherEntries $otherEntries `
                    -AvailableTables $AvailableTables `
                    -ValidateFetchXml $ValidateFetchXml `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -ne $editedEntry) {
                    $candidate = @($current)
                    $candidate[$entryIndex] = $editedEntry
                    try {
                        Test-SetupDataEntry -Entries $candidate
                        $current = $candidate
                        $entriesChanged = $true
                    }
                    catch {
                        Write-Host "The data entry was not updated: $($_.Exception.Message)" -ForegroundColor Red
                    }
                }
            }
            'Remove' {
                $entryIndex = $selectedEntryIndex
                if ($entryIndex -lt 0) {
                    throw 'A data removal action did not identify a configured entry.'
                }
                if ($null -eq $entryIndex) { continue }
                if (Read-YesNo -Prompt "Remove data entry '$(Get-SetupDataEntryLabel -Entry $current[$entryIndex])'?" -DefaultNo) {
                    $current = @($current | Where-Object { $_ -ne $current[$entryIndex] })
                    $entriesChanged = $true
                }
            }
            'Move' {
                $entryIndex = $selectedEntryIndex
                if ($entryIndex -lt 0) {
                    $entryIndex = Select-SetupDataEntryIndex `
                        -Entries @($current) `
                        -Title 'Select the data entry to move' `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                }
                if ($null -eq $entryIndex) { continue }
                $placement = Select-FromMenu `
                    -Title "Move data entry '$(Get-SetupDataEntryLabel -Entry $current[$entryIndex])'" `
                    -Items @(
                        'Above another entry'
                        'Below another entry'
                        'To the top'
                        'To the bottom'
                    ) `
                    -PromptGuidanceLines @(
                        'Order controls the default dependency chain and deletion order.',
                        'Explicit dependsOn names stay with the entry when it moves.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $placement) { continue }
                $entryToMove = $current[$entryIndex]
                $remaining = [System.Collections.Generic.List[object]]::new()
                foreach ($item in @($current | Where-Object { $_ -ne $entryToMove })) {
                    $remaining.Add($item)
                }
                $insertIndex = 0
                if ($placement -eq 2) {
                    $insertIndex = 0
                }
                elseif ($placement -eq 3) {
                    $insertIndex = $remaining.Count
                }
                else {
                    if ($remaining.Count -eq 0) {
                        Write-Host 'Add another data entry before moving this one above or below.' -ForegroundColor Yellow
                        continue
                    }
                    $targetIndex = Select-SetupDataEntryIndex `
                        -Entries @($remaining) `
                        -Title $(if ($placement -eq 0) { 'Move above which data entry?' } else { 'Move below which data entry?' }) `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                    if ($null -eq $targetIndex) { continue }
                    $insertIndex = if ($placement -eq 0) { $targetIndex } else { $targetIndex + 1 }
                }
                $remaining.Insert($insertIndex, $entryToMove)
                $current = @($remaining)
                $entriesChanged = $true
            }
            'ShowEntry' {
                $entryIndex = $selectedEntryIndex
                if ($entryIndex -lt 0) {
                    $entryIndex = Select-SetupDataEntryIndex `
                        -Entries @($current) `
                        -Title 'Select the data entry to show as text' `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                }
                if ($null -eq $entryIndex) { continue }
                Show-SetupDataEntryText -Entry $current[$entryIndex]
            }
            'EditEntry' {
                $entryIndex = $selectedEntryIndex
                if ($entryIndex -lt 0) {
                    $entryIndex = Select-SetupDataEntryIndex `
                        -Entries @($current) `
                        -Title 'Select the data entry to edit as text' `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                }
                if ($null -eq $entryIndex) { continue }
                $otherEntries = @($current | Where-Object { $_ -ne $current[$entryIndex] })
                while ($true) {
                    try {
                        $replacement = Read-SetupDataEntryText `
                            -Entry $current[$entryIndex] `
                            -OtherEntries $otherEntries `
                            -HelpDocRelativePath $HelpDocRelativePath `
                            -HelpRef $HelpRef
                    }
                    catch {
                        Write-Host "The entry was not accepted: $($_.Exception.Message)" -ForegroundColor Red
                        continue
                    }
                    if ($null -eq $replacement) { break }
                    $candidate = @($current)
                    $candidate[$entryIndex] = $replacement
                    try {
                        Test-SetupDataEntry -Entries $candidate
                        $current = $candidate
                        $entriesChanged = $true
                        break
                    }
                    catch {
                        Write-Host "The entry was not accepted: $($_.Exception.Message)" -ForegroundColor Red
                    }
                }
            }
            'MoveUp' {
                if ($selectedEntryIndex -gt 0) {
                    $movedEntry = $current[$selectedEntryIndex]
                    $current[$selectedEntryIndex] = $current[$selectedEntryIndex - 1]
                    $current[$selectedEntryIndex - 1] = $movedEntry
                    $entriesChanged = $true
                }
            }
            'MoveDown' {
                if ($selectedEntryIndex -lt ($current.Count - 1)) {
                    $movedEntry = $current[$selectedEntryIndex]
                    $current[$selectedEntryIndex] = $current[$selectedEntryIndex + 1]
                    $current[$selectedEntryIndex + 1] = $movedEntry
                    $entriesChanged = $true
                }
            }
            'Advanced' {
                $advancedResult = Invoke-SetupDataAdvancedSettingsEditor `
                    -Settings $currentJobSettings `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -ne $advancedResult) {
                    $currentJobSettings = $advancedResult.Settings
                    $jobSettingsChanged = $jobSettingsChanged -or [bool]$advancedResult.Changed
                }
            }
            'Done' {
                try {
                    Test-SetupDataEntry -Entries @($current)
                    return [pscustomobject]@{
                        Entries            = @($current)
                        JobSettings        = $currentJobSettings
                        EntriesChanged     = $entriesChanged
                        JobSettingsChanged = $jobSettingsChanged
                        Changed            = ($entriesChanged -or $jobSettingsChanged)
                    }
                }
                catch {
                    Write-Host "Fix the data configuration before continuing: $($_.Exception.Message)" -ForegroundColor Red
                }
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($focusedAction)) {
            return [pscustomobject]@{
                Entries            = @($current)
                JobSettings        = $currentJobSettings
                EntriesChanged     = $entriesChanged
                JobSettingsChanged = $jobSettingsChanged
                Changed            = ($entriesChanged -or $jobSettingsChanged)
            }
        }
    }
}
