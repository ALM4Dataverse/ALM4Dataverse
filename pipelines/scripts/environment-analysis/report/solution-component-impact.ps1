function Add-AnalysisSolutionComponentReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
    $componentUpdates = @($Report.DeploymentImpact.ComponentUpdates)
    $lines.Add('### Package file changes and component updates')
    $lines.Add('')
    $lines.Add('Mapping paths and solution-package metadata can link some changed files to existing components. This compares package contents only; it does not simulate a solution import.')
    $lines.Add('')
    if ($componentUpdates.Count -eq 0) {
        $lines.Add('No changed package files were identified for existing component updates.')
    }
    else {
        $lines.Add('| Solution | Component type | Components | Changed package files | Assessment |')
        $lines.Add('|---|---|---|---|---|')
        foreach ($update in $componentUpdates) {
            $components = if (@($update.Components).Count -gt 0) { @($update.Components) -join ', ' } else { 'Not identified' }
            $files = @($update.Files | ForEach-Object { [string]$_.Path }) -join ', '
            $componentType = if ([string]::IsNullOrWhiteSpace([string]$update.TypeId)) { [string]$update.Name } else { "$($update.Name) ($($update.TypeId))" }
            $assessment = if ([string]$update.Status -eq 'Updated') { 'Mapped to existing component; import effects are not simulated.' } else { 'Not assessed' }
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$update.Solution)) | $(ConvertTo-AnalysisMarkdownCell $componentType) | $(ConvertTo-AnalysisMarkdownCell $components) | $(ConvertTo-AnalysisMarkdownCell $files) | $(ConvertTo-AnalysisMarkdownCell $assessment) |")
        }
    }
    $lines.Add('')
    $lines.Add('### Solution component coverage')
    $lines.Add('')
    $knownTypeCount = [int]$Report.ComponentTypeCoverage.KnownTypeCount
    $observedTypeCount = [int]$Report.ComponentTypeCoverage.ObservedTypeCount
    $identityCount = [int]$Report.ComponentTypeCoverage.IdentityComparableCount
    $manifestCount = [int]$Report.ComponentTypeCoverage.ManifestRootComponentCount
    $identityCoverage = [math]::Round([double]$Report.ComponentTypeCoverage.IdentityCoveragePercent, 2)
    $targetComparedCount = [int]$Report.ComponentTypeCoverage.TargetComparedCount
    $targetUncomparedCount = [int]$Report.ComponentTypeCoverage.TargetUncomparedCount
    $targetComparisonCoverage = [math]::Round([double]$Report.ComponentTypeCoverage.TargetComparisonCoveragePercent, 2)
    $knownTypePhrase = if ($knownTypeCount -eq 1) { '1 component type' } else { "$knownTypeCount component types" }
    $observedTypePhrase = if ($observedTypeCount -eq 1) { '1 component type' } else { "$observedTypeCount component types" }
    $lines.Add("The report found $knownTypePhrase in Dataverse and $observedTypePhrase in solution packages, including types not listed by Dataverse. It matched $identityCount of $manifestCount components between packages ($identityCoverage%) and compared $targetComparedCount of them with the current environment ($targetComparisonCoverage%). It could not compare $targetUncomparedCount of these components with the environment. Matches use the component type and package ID, or the schema name when no ID is available. Components without enough information to match are listed as not compared.")
    $lines.Add('')
    $lines.Add('When Dataverse can identify a component''s table and record name, the report includes a link to that record. If it cannot identify the table, package comparison can still be performed.')
    $lines.Add('')
    $componentMappings = @($Report.ComponentMappings)
    if ($componentMappings.Count -eq 0) {
        $lines.Add('No components were listed in the available solution packages.')
    }
    else {
        $lines.Add('| Solution | Found in | Component type | Component | Dataverse table | Record name column | How matched | Comparison with environment | Target record |')
        $lines.Add('|---|---|---|---|---|---|---|---|---|')
        foreach ($mapping in $componentMappings) {
            $tableName = if ([string]::IsNullOrWhiteSpace([string]$mapping.DataverseTable)) { 'Not identified' } else { [string]$mapping.DataverseTable }
            $nameAttribute = if ([string]::IsNullOrWhiteSpace([string]$mapping.PrimaryNameAttribute)) { 'Not identified' } else { [string]$mapping.PrimaryNameAttribute }
            $coverage = Get-AnalysisComponentMatchLabel -Mapping $mapping
            $recordLink = Get-AnalysisMarkdownRecordLink -Item $mapping
            $source = Get-AnalysisReportSourceLabel -Source ([string]$mapping.Source)
            $targetComparison = Get-AnalysisTargetComparisonLabel -Mapping $mapping
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$mapping.Solution)) | $(ConvertTo-AnalysisMarkdownCell $source) | $(ConvertTo-AnalysisMarkdownCell ("$($mapping.TypeName) ($($mapping.TypeId))")) | $(ConvertTo-AnalysisMarkdownCell ([string]$mapping.ComponentName)) | $(ConvertTo-AnalysisMarkdownCell $tableName) | $(ConvertTo-AnalysisMarkdownCell $nameAttribute) | $(ConvertTo-AnalysisMarkdownCell $coverage) | $(ConvertTo-AnalysisMarkdownCell $targetComparison) | $recordLink |")
        }
    }
    $lines.Add('')
    $lines.Add('### Unsupported component types')
    $lines.Add('')
    $lines.Add('These component types were found in the solution packages but could not be fully compared with the environment. The reason is shown for each type.')
    $lines.Add('')
    $lines.Add('Managed identity application and tenant IDs are replaced during deployment and are not compared by this report.')
    $lines.Add('')
    $unsupportedTypes = @($Report.UnsupportedComponentTypes)
    if ($unsupportedTypes.Count -eq 0) {
        $lines.Add('No unsupported component types were observed.')
    }
    else {
        $lines.Add('| Solution | Component type | Count | Found in | Why it was not compared |')
        $lines.Add('|---|---|---:|---|---|')
        foreach ($componentType in $unsupportedTypes) {
            $sources = @($componentType.Sources | ForEach-Object { Get-AnalysisReportSourceLabel -Source ([string]$_) }) -join ', '
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$componentType.Solution)) | $(ConvertTo-AnalysisMarkdownCell ("$($componentType.Name) ($($componentType.TypeId))")) | $($componentType.Count) | $(ConvertTo-AnalysisMarkdownCell $sources) | $(ConvertTo-AnalysisMarkdownCell ([string]$componentType.Comparison)) |")
        }
    }
}