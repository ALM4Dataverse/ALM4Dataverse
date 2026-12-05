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
