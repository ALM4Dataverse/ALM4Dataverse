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

function Get-AnalysisReportStatusLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Status = '')

    switch ($Status) {
        'Assessed' { return 'Assessed' }
        'PartiallyAssessed' { return 'Partially assessed' }
        { $_ -in 'NotAssessed', 'Unassessed' } { return 'Not assessed' }
        'NotConfigured' { return 'Not configured' }
        'Excluded' { return 'Excluded' }
        { $_ -in 'NotCompared', 'NotComparedByIdentity', 'NotComparedInLive', 'NotComparedInManagedLive', 'UpdatesNotCompared' } { return 'Not compared' }
        'NotEvaluated' { return 'Not checked' }
        default {
            if ([string]::IsNullOrWhiteSpace($Status)) { return 'Unknown' }
            return [regex]::Replace($Status, '(?<!^)([A-Z])', ' $1')
        }
    }
}

function Get-AnalysisReportSourceLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Source = '')

    switch ($Source) {
        'Baseline' { return 'Last deployed build' }
        'Candidate' { return 'Proposed build' }
        { $_ -in 'Live', 'LiveSolutionComponents', 'ManagedLiveInventory' } { return 'Current environment' }
        default { return $Source }
    }
}

function Get-AnalysisConfiguredItemTypeLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Type = '')

    switch ($Type) {
        'Asset' { return 'Asset files' }
        'SolutionPackageMapping' { return 'Mapped solution files' }
        'DeploymentHook' { return 'Deployment hook' }
        'CmrApp' { return 'CMR app' }
        'ProcessOwnership' { return 'Process ownership and activation' }
        'ManagedIdentity' { return 'Managed identity' }
        'PublishCustomizations' { return 'Customization publishing' }
        'SolutionImportMode' { return 'Solution import behavior' }
        'InfrastructureParameter' { return 'Infrastructure parameter values' }
        'DataBaseline' { return 'Data drift since last deployment' }
        'DataDeploymentParameters' { return 'Data deployment settings' }
        'DataLookupColumns' { return 'Lookup fields' }
        'DataDeletionHook' { return 'Data deletion hook' }
        'DataDeletionParameters' { return 'Data deletion settings' }
        'DataFileColumns' { return 'File attachments' }
        'OrganizationSetting' { return 'Organization setting' }
        'OrgDbOrgSetting' { return 'Organization database setting' }
        'PowerPlatformSetting' { return 'Power Platform setting' }
        'EnvironmentVariable' { return 'Environment variable' }
        'ConnectionReference' { return 'Connection reference' }
        'InfrastructureModule' { return 'Infrastructure module' }
        'CodeApp' { return 'Code App' }
        'CodeSite' { return 'Power Pages code site' }
        'ClassicPowerPagesSite' { return 'Classic Power Pages site' }
        'SharePointPnPTemplate' { return 'SharePoint template' }
        'FabricWorkspace' { return 'Fabric workspace' }
        'SecurityRoleAssignment' { return 'Security role assignment' }
        'ColumnSecurityProfileAssignment' { return 'Column security profile assignment' }
        'TeamMembershipAssignment' { return 'Team membership assignment' }
        'PackageDeployerDeployment' { return 'Package Deployer deployment' }
        default {
            if ([string]::IsNullOrWhiteSpace($Type)) { return 'Other' }
            return [regex]::Replace($Type, '(?<!^)([A-Z])', ' $1')
        }
    }
}

function Get-AnalysisComponentMatchLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Mapping)

    $identityStatus = if ($null -ne $Mapping.PSObject.Properties['IdentityStatus']) { [string]$Mapping.IdentityStatus } else { '' }
    $mappingStatus = if ($null -ne $Mapping.PSObject.Properties['MappingStatus']) { [string]$Mapping.MappingStatus } else { '' }
    if ($identityStatus -eq 'MissingIdentity') {
        return 'No component ID or schema name to match'
    }
    if ($mappingStatus -eq 'Mapped') {
        return 'Matched; Dataverse table identified'
    }
    return 'Matched by component type and ID or schema name'
}

function Get-AnalysisTargetComparisonLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Mapping)

    switch ([string]$Mapping.TargetComparisonStatus) {
        'Compared' { return 'Compared with the environment' }
        'ObservedInLive' { return 'Found in current environment' }
        'MissingManifestIdentity' { return 'Not compared: no component ID in the package' }
        'TargetSolutionNotInstalled' { return 'Not compared: solution is not installed' }
        'NotComparedInManagedLive' { return 'Not compared: unsupported component type' }
        'NotEvaluated' { return 'Not checked' }
        default { return Get-AnalysisReportStatusLabel -Status ([string]$Mapping.TargetComparisonStatus) }
    }
}

function Get-AnalysisFindingLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Finding)

    switch ([string]$Finding.Kind) {
        'UnmanagedLayer' { return 'Unmanaged customization' }
        'InstalledVersionDiffersFromBaseline' { return 'Solution version differs from last deployment' }
        'SolutionNotInstalled' { return 'Solution not installed' }
        'LiveComponentAddedSinceBaseline' { return 'Component added since last deployment' }
        'LiveComponentMissingFromBaseline' { return 'Component missing since last deployment' }
        'ComponentAddedInCandidate' { return 'Component added to proposed build' }
        'ComponentRemovedInCandidate' { return 'Component removed from proposed build' }
        'ComponentAddedByCandidate' { return 'Component may be added by proposed build' }
        'ComponentRemovedByCandidate' { return 'Component may be removed by proposed build' }
        'CandidateVersionOlderThanInstalled' { return 'Proposed build has an older solution version' }
        'MissingDependencyInCandidate' { return 'Required component is missing' }
        'NoBaselinePackage' { return 'No package from last deployment' }
        'SolutionRemovedFromCandidate' { return 'Solution removed from proposed build' }
        'SolutionPackageMissing' { return 'Solution package unavailable' }
        'CandidatePackageContentDiffersFromBaseline' { return 'Package files differ from last deployed build' }
        'LivePackageContentDiffersFromBaseline' { return 'Environment package files differ from last deployed build' }
        'CandidatePackageContentDiffersFromLive' { return 'Proposed package files differ from environment' }
        default { return [regex]::Replace([string]$Finding.Kind, '(?<!^)([A-Z])', ' $1') }
    }
}

function Get-AnalysisFindingDescription {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Finding)

    $name = if ($Finding.PSObject.Properties['Name']) { [string]$Finding.Name } else { '' }
    $type = if ($Finding.PSObject.Properties['Type']) { [string]$Finding.Type } else { '' }
    switch ([string]$Finding.Kind) {
        'UnmanagedLayer' { return "This component has an unmanaged customization in the '$($Finding.LayerName)' layer." }
        'InstalledVersionDiffersFromBaseline' { return "The installed version $($Finding.Actual) differs from the version $($Finding.Expected) in the last deployed build." }
        'SolutionNotInstalled' { return 'The configured solution is not installed in this environment.' }
        'LiveComponentAddedSinceBaseline' { return "The current environment has component '$name' (type $type), which was not in the last deployed build." }
        'LiveComponentMissingFromBaseline' { return "The last deployed build included component '$name' (type $type), but it is not in the current environment." }
        'ComponentAddedInCandidate' { return "The proposed build adds component '$name' (type $type) compared with the last deployed build." }
        'ComponentRemovedInCandidate' { return "The proposed build removes component '$name' (type $type) compared with the last deployed build." }
        'ComponentAddedByCandidate' { return "The proposed build may add component '$name' (type $type) to this environment." }
        'ComponentRemovedByCandidate' { return "The proposed build may remove component '$name' (type $type) from this environment." }
        'CandidateVersionOlderThanInstalled' { return 'The proposed build has an older solution version than the one installed in this environment.' }
        'MissingDependencyInCandidate' { return "The proposed build is missing dependency '$($Finding.Name)' (type $($Finding.Type)), required by '$($Finding.Parent)'." }
        'NoBaselinePackage' { return 'No package for this solution was found in the last deployed build, so the report could not check changes since that deployment.' }
        'SolutionRemovedFromCandidate' { return 'The proposed build does not include this solution, which was in the last deployed build.' }
        'SolutionPackageMissing' { return 'The solution package was not found in either build, so the report could not compare it.' }
        { $_ -in 'CandidatePackageContentDiffersFromBaseline', 'LivePackageContentDiffersFromBaseline', 'CandidatePackageContentDiffersFromLive' } {
            $files = @($Finding.Files)
            $paths = @($files | ForEach-Object { [string]$_.Path } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $fileSummary = if ($paths.Count -eq 0) { "$($files.Count) file(s)" } else { ($paths | Select-Object -First 3) -join ', ' }
            if ($paths.Count -gt 3) { $fileSummary += ", and $($paths.Count - 3) more" }
            $explanation = switch ([string]$Finding.Kind) {
                'CandidatePackageContentDiffersFromBaseline' { 'The proposed package files differ from the last deployed build. This does not show exactly what an import will change.' }
                'LivePackageContentDiffersFromBaseline' { 'The exported environment package differs from the last deployed build. Environment-specific details can cause these differences.' }
                'CandidatePackageContentDiffersFromLive' { 'The proposed package files differ from the current environment export. This does not simulate an import and may include environment-specific details.' }
            }
            return "$explanation Files: $fileSummary."
        }
        default {
            $description = if ($null -ne $Finding.PSObject.Properties['Reason']) { [string]$Finding.Reason } else { '' }
            if ([string]::IsNullOrWhiteSpace($description)) {
                $description = [regex]::Replace([string]$Finding.Kind, '(?<!^)([A-Z])', ' $1')
            }
            return $description
        }
    }
}
