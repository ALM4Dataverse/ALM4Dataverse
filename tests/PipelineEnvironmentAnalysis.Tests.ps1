BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $script:analysisScript = Join-Path $repoRoot 'pipelines/scripts/analyze-environment.ps1'
    Add-Type -AssemblyName System.IO.Compression

    function Get-DataverseConnection {
        [CmdletBinding()]
        param([switch]$GetDefault)
        $null = $GetDefault
        return [pscustomobject]@{ Id = 'read-only-test-connection' }
    }

    function Get-DataverseRecord {
        [CmdletBinding()]
        param($Connection, $TableName, $Columns, $Id, $FilterValues, $InputObject, $MatchOn, $FetchXml, $Top)
        $null = @($Connection, $TableName, $Columns, $Id, $FilterValues, $InputObject, $MatchOn, $FetchXml, $Top)
    }

    function Get-TestAttribute {
        [CmdletBinding()]
        param($EntityName, $AttributeName, $Connection)
        $null = @($EntityName, $AttributeName, $Connection)
    }

    function Get-TestEntity {
        [CmdletBinding()]
        param($EntityName, $Connection, [switch]$ExcludeAttributes, [switch]$ExcludeRelationships, [switch]$ExcludePrivileges)
        $null = @($EntityName, $Connection, $ExcludeAttributes, $ExcludeRelationships, $ExcludePrivileges)
    }

    function Get-TestOrganizationSetting {
        [CmdletBinding()]
        param($Connection, [switch]$OrgDbOrgSettings)
        $null = @($Connection, $OrgDbOrgSettings)
    }

    Set-Item -Path 'Function:Get-DataverseAttributeMetadata' -Value (Get-Command Get-TestAttribute -CommandType Function).ScriptBlock
    Set-Item -Path 'Function:Get-DataverseEntityMetadata' -Value (Get-Command Get-TestEntity -CommandType Function).ScriptBlock
    Set-Item -Path 'Function:Get-DataverseOrganizationSettings' -Value (Get-Command Get-TestOrganizationSetting -CommandType Function).ScriptBlock

    function Get-DataverseWhoAmI {
        [CmdletBinding()]
        param()
        return [pscustomobject]@{ OrganizationId = 'analysis-test-organization-id' }
    }

    function Get-DataverseRecordsFolder {
        [CmdletBinding()]
        param($InputPath, [switch]$deletions)
        $null = @($InputPath, $deletions)
    }

    function Get-DataverseFileData {
        [CmdletBinding()]
        param($Connection, $TableName, $Id, $ColumnName, [switch]$AsBytes)
        $null = @($Connection, $TableName, $Id, $ColumnName, $AsBytes)
    }

    function Export-DataverseSolution {
        [CmdletBinding()]
        param($Connection, $SolutionName, [switch]$Managed, $OutFile)
        $null = @($Connection, $SolutionName, $Managed, $OutFile)
    }

    function Import-DataverseSolution {
        [CmdletBinding()]
        param($InFile)
        $null = $InFile
    }

    function Set-DataverseRecord {
        [CmdletBinding(SupportsShouldProcess = $true)]
        param($TableName, $InputObject)
        $null = $InputObject
        $null = $PSCmdlet.ShouldProcess($TableName, 'Set Dataverse record')
    }

    function Remove-DataverseRecord {
        [CmdletBinding(SupportsShouldProcess = $true)]
        param($TableName, $InputObject, $MatchOn, [switch]$IfExists)
        $null = @($InputObject, $MatchOn, $IfExists)
        $null = $PSCmdlet.ShouldProcess($TableName, 'Remove Dataverse record')
    }

    function New-AnalysisTestPackage {
        [CmdletBinding(SupportsShouldProcess = $true)]
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][string]$Version,
            [Parameter()][object[]]$Components = @(),
            [Parameter()][string]$Content = 'test',
            [Parameter()][string[]]$MissingDependencies = @(),
            [Parameter()][System.Collections.IDictionary]$PackageFiles = @{}
        )

        if (-not $PSCmdlet.ShouldProcess($Path, 'Create test solution package')) {
            return
        }
        $file = [System.IO.File]::Open($Path, [System.IO.FileMode]::Create)
        $archive = [System.IO.Compression.ZipArchive]::new($file, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $rootComponents = ($Components | ForEach-Object {
                    if ($_ -is [string]) {
                        '<RootComponent type="29" schemaName="{0}" />' -f $_
                    }
                    else {
                        $componentTypeProperty = $_.PSObject.Properties['Type']
                        $componentIdProperty = $_.PSObject.Properties['Id']
                        $componentNameProperty = $_.PSObject.Properties['Name']
                        $componentType = if ($null -ne $componentTypeProperty) { [string]$componentTypeProperty.Value } else { '29' }
                        $componentId = if ($null -ne $componentIdProperty) { [string]$componentIdProperty.Value } else { '' }
                        $componentName = if ($null -ne $componentNameProperty) { [string]$componentNameProperty.Value } else { '' }
                        '<RootComponent type="{0}" id="{1}" schemaName="{2}" />' -f $componentType, $componentId, $componentName
                    }
                }) -join ''
            $missingDependenciesXml = $MissingDependencies -join ''
            $manifest = '<ImportExportXml><SolutionManifest><Version>{0}</Version><RootComponents>{1}</RootComponents><MissingDependencies>{2}</MissingDependencies></SolutionManifest></ImportExportXml>' -f $Version, $rootComponents, $missingDependenciesXml
            foreach ($item in @(
                    [pscustomobject]@{ Name = 'solution.xml'; Content = $manifest }
                    [pscustomobject]@{ Name = 'customizations.xml'; Content = $Content }
                ) + @(
                    foreach ($packagePath in $PackageFiles.Keys) {
                        [pscustomobject]@{ Name = [string]$packagePath; Content = [string]$PackageFiles[$packagePath] }
                    }
                )) {
                $entry = $archive.CreateEntry($item.Name)
                $writer = [System.IO.StreamWriter]::new($entry.Open())
                try { $writer.Write($item.Content) } finally { $writer.Dispose() }
            }
        }
        finally {
            $archive.Dispose()
            $file.Dispose()
        }
    }

    function New-AnalysisTestArtifact {
        [CmdletBinding(SupportsShouldProcess = $true)]
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][string]$Version,
            [Parameter()][object[]]$Components = @(),
            [Parameter()][string]$Content = 'test',
            [Parameter()][string[]]$MissingDependencies = @(),
            [Parameter()][System.Collections.IDictionary]$PackageFiles = @{}
        )
        if (-not $PSCmdlet.ShouldProcess($Path, 'Create test artifact')) {
            return
        }
        New-Item -ItemType Directory -Path (Join-Path $Path 'solutions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $Path 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }) }"
        foreach ($fileName in @('Example.zip', 'Example_managed.zip')) {
            New-AnalysisTestPackage -Path (Join-Path $Path "solutions/$fileName") -Version $Version -Components $Components -Content $Content -MissingDependencies $MissingDependencies -PackageFiles $PackageFiles
        }
    }
}

Describe 'Read-only Dataverse environment analysis' {
    BeforeEach {
        $script:savedAnalysisEnvironment = @{
            DATAVERSE_URL = $env:DATAVERSE_URL
            ALM_ENVIRONMENT_NAME = $env:ALM_ENVIRONMENT_NAME
        }
        $script:savedAnalysisRuntimeEnvironment = @{}
        foreach ($item in @(Get-Item Env:\* | Where-Object Name -Match '^(DataverseEnvVar_|DataverseConnRef_|DATAVERSE_CONNECTION_REFS$|DATAVERSE_CONN_REFS$)')) {
            $script:savedAnalysisRuntimeEnvironment[$item.Name] = $item.Value
            Remove-Item -LiteralPath "Env:$($item.Name)" -ErrorAction SilentlyContinue
        }
        $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
        $env:ALM_ENVIRONMENT_NAME = 'TEST'
        $script:baselinePath = Join-Path $TestDrive 'baseline'
        $script:candidatePath = Join-Path $TestDrive 'candidate'
        $script:reportPath = Join-Path $TestDrive 'analysis/report.json'
        foreach ($artifactPath in @($script:baselinePath, $script:candidatePath)) {
            if (Test-Path -LiteralPath $artifactPath -PathType Container) {
                Remove-Item -LiteralPath $artifactPath -Recurse -Force
            }
        }
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components @('example_flow') -Content 'baseline'
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components @('example_flow', 'new_flow') -Content 'candidate'

        Mock Get-DataverseConnection { [pscustomobject]@{ Id = 'read-only-test-connection' } }
        Mock Get-DataverseAttributeMetadata {
            [pscustomobject]@{
                OptionSet = [pscustomobject]@{
                    Options = @(
                        [pscustomobject]@{
                            Value = 1
                            Label = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Entity' } }
                        }
                        [pscustomobject]@{
                            Value = 2
                            Label = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Attribute' } }
                        }
                        [pscustomobject]@{
                            Value = 29
                            Label = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Workflow' } }
                        }
                    )
                }
            }
        }
        Mock Get-DataverseEntityMetadata { return @() }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false }
                }
                'solutioncomponent' {
                    return @(
                        [pscustomobject]@{ componenttype = 29; objectid = 'component-id' }
                        [pscustomobject]@{ componenttype = 2; objectid = 'attribute-id' }
                    )
                }
                'msdyn_componentlayer' {
                    return [pscustomobject]@{ msdyn_componentid = 'component-id'; msdyn_solutioncomponentname = 'Example flow'; msdyn_solutionname = 'Active'; msdyn_order = 0 }
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }
        Mock Export-DataverseSolution {
            New-AnalysisTestPackage -Path $OutFile -Version '1.0.1.0' -Components @('example_flow') -Content 'live-export'
        }
        Mock Import-DataverseSolution { throw 'Analyzer attempted a solution import.' }
        Mock Set-DataverseRecord { throw 'Analyzer attempted a Dataverse write.' }
        Mock Remove-DataverseRecord { throw 'Analyzer attempted a Dataverse delete.' }
        if (Test-Path -LiteralPath $script:reportPath) {
            Remove-Item -LiteralPath $script:reportPath -Force
        }
    }

    AfterEach {
        foreach ($name in $script:savedAnalysisEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedAnalysisEnvironment[$name])
        }
        foreach ($item in @(Get-Item Env:\* | Where-Object Name -Match '^(DataverseEnvVar_|DataverseConnRef_|DATAVERSE_CONNECTION_REFS$|DATAVERSE_CONN_REFS$)')) {
            Remove-Item -LiteralPath "Env:$($item.Name)" -ErrorAction SilentlyContinue
        }
        foreach ($name in $script:savedAnalysisRuntimeEnvironment.Keys) {
            Set-Item -Path "Env:$name" -Value $script:savedAnalysisRuntimeEnvironment[$name]
        }
    }

    It 'reports version drift, unmanaged layers and candidate component changes without writes' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; deployUnmanaged = `$true }) }"
        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -BaselineBuildId 100 -CandidateBuildId 200 -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $summaryPath = [System.IO.Path]::ChangeExtension($script:reportPath, '.md')
        $summary = Get-Content -LiteralPath $summaryPath -Raw
        $report.ReadOnly | Should -BeTrue
        $summary | Should -Match '# PREVIEW: Environment comparison: TEST'
        $summary | Should -Match '\[!WARNING\]'
        $summary | Should -Match 'Results could be incomplete or incorrect'
        $summary | Should -Match '\| Last deployed build \| Proposed build \| Environment drift \| Deployment impact \|'
        $summary | Should -Match 'It does not import solutions or change Dataverse records'
        $summary | Should -Match 'Solution version differs from last deployment'
        $summary | Should -Match 'Component added to proposed build'
        $summary | Should -Match '2 confirmed differences'
        $summary | Should -Match 'Attribute \(2\)'
        $summary | Should -Match 'These components could not be identified well enough to match them to the current environment'
        $summary | Should -Not -Match '(?i)\b(candidate|baseline)\b|InstalledVersionDiffersFromBaseline|ComponentAddedByCandidate|PartiallyAssessed|NotComparedByIdentity'
        $report.Builds.Baseline.Id | Should -Be '100'
        $report.Builds.Baseline.State | Should -Be 'Available'
        $report.Builds.Candidate.Id | Should -Be '200'
        $report.Drift.Status | Should -Be 'Assessed'
        $report.DeploymentImpact.Status | Should -Be 'PartiallyAssessed'
        $report.Drift.ConfirmedFindingCount | Should -BeGreaterThan 0
        $report.DeploymentImpact.PossibleRiskCount | Should -BeGreaterThan 0
        $report.Solutions[0].ConfirmedFindings.Kind | Should -Contain 'UnmanagedLayer'
        $report.Solutions[0].ConfirmedFindings.Kind | Should -Contain 'InstalledVersionDiffersFromBaseline'
        $report.Solutions[0].PossibleRisks.Kind | Should -Contain 'ComponentAddedInCandidate'
        $report.Solutions[0].PossibleRisks.Kind | Should -Contain 'CandidatePackageContentDiffersFromBaseline'
        $report.Solutions[0].PossibleRisks.Kind | Should -Contain 'LivePackageContentDiffersFromBaseline'
        $report.UnsupportedComponentTypes.TypeId | Should -Contain '2'
        ($report.UnsupportedComponentTypes | Where-Object TypeId -eq '2').Name | Should -Be 'Attribute'
        ($report.UnsupportedComponentTypes | Where-Object TypeId -eq '2').Status | Should -Be 'NotComparedByIdentity'
        $report.DeploymentImpact.ComponentUpdates | Should -Not -BeNullOrEmpty
        ($report.DeploymentImpact.ComponentUpdates | Where-Object TypeId -eq '29').Components | Should -Contain 'example_flow'
        ($report.UnsupportedComponentTypes | Where-Object TypeId -eq '29').Status | Should -Be 'UpdatesNotCompared'
        Should -Invoke Export-DataverseSolution -Times 1 -Exactly -ParameterFilter { $SolutionName -eq 'Example' -and -not $Managed }
        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        Should -Invoke Set-DataverseRecord -Times 0 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'analyses the managed package DEPLOY imports by default and reports its kind and path' {
        New-AnalysisTestPackage -Path (Join-Path $script:baselinePath 'solutions/Example_managed.zip') -Version '1.0.0.0' -Components @([pscustomobject]@{ Type = '29'; Name = 'managed_flow' }) -Content 'managed-baseline'
        New-AnalysisTestPackage -Path (Join-Path $script:baselinePath 'solutions/Example.zip') -Version '9.0.0.0' -Components @([pscustomobject]@{ Type = '29'; Name = 'unmanaged_flow' }) -Content 'unmanaged-baseline'
        New-AnalysisTestPackage -Path (Join-Path $script:candidatePath 'solutions/Example_managed.zip') -Version '1.1.0.0' -Components @(
            [pscustomobject]@{ Type = '29'; Name = 'managed_flow' }
            [pscustomobject]@{ Type = '29'; Name = 'new_managed_flow' }
        ) -Content 'managed-candidate'
        New-AnalysisTestPackage -Path (Join-Path $script:candidatePath 'solutions/Example.zip') -Version '9.1.0.0' -Components @([pscustomobject]@{ Type = '29'; Name = 'unmanaged_flow' }) -Content 'unmanaged-candidate'

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $report.Solutions[0].BaselinePackageKind | Should -Be 'Managed'
        $report.Solutions[0].BaselinePackagePath | Should -Be 'solutions/Example_managed.zip'
        $report.Solutions[0].CandidatePackageKind | Should -Be 'Managed'
        $report.Solutions[0].CandidatePackagePath | Should -Be 'solutions/Example_managed.zip'
        $report.Solutions[0].BaselineVersion | Should -Be '1.0.0.0'
        $report.Solutions[0].CandidateVersion | Should -Be '1.1.0.0'
        $report.DeploymentImpact.Solutions[0].PackageKind | Should -Be 'Managed'
        $report.DeploymentImpact.Solutions[0].PackagePath | Should -Be 'solutions/Example_managed.zip'
        $summary | Should -Match 'Deployment selects the \*\*Managed\*\* \(`solutions/Example_managed\.zip`\) package\.'
        $report.Solutions[0].PossibleRisks.Kind | Should -Not -Contain 'CandidatePackageContentDiffersFromLive'
        $reportText | Should -Not -Match 'unmanaged_flow|managed-baseline|unmanaged-baseline'
    }

    It 'selects the unmanaged package for a solution configured with deployUnmanaged' {
        New-AnalysisTestPackage -Path (Join-Path $script:candidatePath 'solutions/Example_managed.zip') -Version '1.1.0.0' -Components @([pscustomobject]@{ Type = '29'; Name = 'managed_flow' }) -Content 'managed-candidate'
        New-AnalysisTestPackage -Path (Join-Path $script:candidatePath 'solutions/Example.zip') -Version '2.0.0.0' -Components @([pscustomobject]@{ Type = '29'; Name = 'unmanaged_flow' }) -Content 'unmanaged-candidate'
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; deployUnmanaged = `$true }) }"

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $report.Solutions[0].BaselinePackageKind | Should -Be 'Managed'
        $report.Solutions[0].BaselinePackagePath | Should -Be 'solutions/Example_managed.zip'
        $report.Solutions[0].CandidatePackageKind | Should -Be 'Unmanaged'
        $report.Solutions[0].CandidatePackagePath | Should -Be 'solutions/Example.zip'
        $report.Solutions[0].CandidateVersion | Should -Be '2.0.0.0'
        $summary | Should -Match 'Deployment selects the \*\*Unmanaged\*\* \(`solutions/Example\.zip`\) package\.'
    }

    It 'forces unmanaged packages for every analyzed solution with UseUnmanagedSolutions' {
        New-AnalysisTestPackage -Path (Join-Path $script:candidatePath 'solutions/Example_managed.zip') -Version '1.1.0.0' -Components @([pscustomobject]@{ Type = '29'; Name = 'managed_flow' }) -Content 'managed-candidate'
        New-AnalysisTestPackage -Path (Join-Path $script:candidatePath 'solutions/Example.zip') -Version '3.0.0.0' -Components @([pscustomobject]@{ Type = '29'; Name = 'unmanaged_flow' }) -Content 'unmanaged-candidate'
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; deployUnmanaged = `$false }) }"

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath -UseUnmanagedSolutions

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.Solutions[0].BaselinePackageKind | Should -Be 'Unmanaged'
        $report.Solutions[0].BaselinePackagePath | Should -Be 'solutions/Example.zip'
        $report.Solutions[0].CandidatePackageKind | Should -Be 'Unmanaged'
        $report.Solutions[0].CandidatePackagePath | Should -Be 'solutions/Example.zip'
        $report.Solutions[0].CandidateVersion | Should -Be '3.0.0.0'
    }

    It 'loads candidate and baseline configuration through merged artifact defaults' {
        $defaultsText = Get-Content -LiteralPath (Join-Path $repoRoot 'alm-config-defaults.psd1') -Raw
        $baselineDefaults = $defaultsText -replace '(?s)\}\s*$', "    hooks = @{ postDeploy = @('hooks/removed.ps1') }`n}`n"
        $candidateDefaults = $defaultsText -replace 'organizationSettings = @\{\}', "organizationSettings = @{ inheritedsetting = 'inherited-setting-value' }"
        $candidateDefaults = $candidateDefaults -replace '(?s)\}\s*$', "    hooks = @{ preDeploy = @('hooks/inherited.ps1') }`n}`n"
        foreach ($artifactPath in @($script:baselinePath, $script:candidatePath)) {
            New-Item -ItemType Directory -Path (Join-Path $artifactPath 'alm') -Force | Out-Null
        }
        Set-Content -LiteralPath (Join-Path $script:baselinePath 'alm/alm-config-defaults.psd1') -Value $baselineDefaults
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm/alm-config-defaults.psd1') -Value $candidateDefaults

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $hookPaths = @($report.DeploymentImpact.Hooks.Operations.Path)
        $hookPaths | Should -Contain 'hooks/inherited.ps1'
        $hookPaths | Should -Contain 'hooks/removed.ps1'
        @($report.UnsupportedConfiguredComponents | Where-Object Type -eq 'DeploymentHook').Name | Should -Contain 'hooks/inherited.ps1'
        @($report.DeploymentImpact.Settings.Operations.Name) | Should -Contain 'inheritedsetting'
        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $reportText | Should -Not -Match 'inherited-setting-value'
    }

    It 'links mapped package-file changes to one existing manifest component' {
        $components = @([pscustomobject]@{ Type = '29'; Name = 'example_flow' })
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components $components -Content 'live-export' -PackageFiles @{
            'PluginAssemblies/example_flow.dll' = 'baseline-plugin'
            'WebResources/example_flow/site.js' = 'baseline-web-resource'
            'Other/example_flow.json' = 'baseline-package-file'
        }
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components $components -Content 'live-export' -PackageFiles @{
            'PluginAssemblies/example_flow.dll' = 'candidate-plugin'
            'WebResources/example_flow/site.js' = 'candidate-web-resource'
            'Other/example_flow.json' = 'candidate-package-file'
        }
        $mappingConfig = @'
@{
    solutions = @(
        @{
            name = 'Example'
            deployUnmanaged = $true
            mappings = @(
                @{ type = 'FileToFile'; source = 'plugins/example_flow/example_flow.dll'; destination = 'PluginAssemblies/example_flow.dll' }
                @{ type = 'Folder'; source = 'webresources/example_flow'; destination = 'WebResources' }
                @{ type = 'FileToPath'; source = 'other-resources'; destination = 'Other/*.json' }
            )
        }
    )
}
'@
        Set-Content -LiteralPath (Join-Path $script:baselinePath 'alm-config.psd1') -Value $mappingConfig
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value $mappingConfig

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $updates = @($report.DeploymentImpact.ComponentUpdates)
        $updates.Count | Should -Be 1
        $updates[0].Status | Should -Be 'Updated'
        $updates[0].Components | Should -Contain 'example_flow'
        $updates[0].Files.Path | Should -Contain 'PluginAssemblies/example_flow.dll'
        $updates[0].Files.Path | Should -Contain 'WebResources/example_flow/site.js'
        $updates[0].Files.Path | Should -Contain 'Other/example_flow.json'
        @($report.UnsupportedConfiguredComponents | Where-Object { $null -ne $_ } | ForEach-Object { $_.Type }) | Should -Not -Contain 'SolutionPackageMapping'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match 'Mapped to existing component; import effects are not simulated'
        $reportText | Should -Not -Match 'candidate-plugin|baseline-plugin|candidate-web-resource|baseline-web-resource|candidate-package-file|baseline-package-file'
    }

    It 'leaves changed package files not covered by a mapping unassessed' {
        $components = @([pscustomobject]@{ Type = '29'; Name = 'example_flow' })
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components $components -Content 'live-export' -PackageFiles @{ 'PluginAssemblies/example_flow.dll' = 'baseline-file' }
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components $components -Content 'live-export' -PackageFiles @{ 'PluginAssemblies/example_flow.dll' = 'candidate-file' }
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; deployUnmanaged = `$true }) }"

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.ComponentUpdates.Status | Should -Contain 'UpdatesNotCompared'
        $report.DeploymentImpact.ComponentUpdates.Status | Should -Not -Contain 'Updated'
        @($report.UnsupportedConfiguredComponents | Where-Object { $null -ne $_ } | ForEach-Object { $_.Type }) | Should -Not -Contain 'SolutionPackageMapping'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match 'Not assessed'
        $summary | Should -Match 'PluginAssemblies/example_flow.dll'
    }

    It 'leaves changed package files unassessed when mappings overlap' {
        $components = @([pscustomobject]@{ Type = '29'; Name = 'example_flow' })
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components $components -Content 'live-export' -PackageFiles @{ 'PluginAssemblies/example_flow.dll' = 'baseline-file' }
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components $components -Content 'live-export' -PackageFiles @{ 'PluginAssemblies/example_flow.dll' = 'candidate-file' }
        $mappingConfig = @'
@{
    solutions = @(
        @{
            name = 'Example'
            deployUnmanaged = $true
            mappings = @(
                @{ type = 'FileToFile'; source = 'plugins/first/example_flow.dll'; destination = 'PluginAssemblies/example_flow.dll' }
                @{ type = 'FileToFile'; source = 'plugins/second/example_flow.dll'; destination = 'PluginAssemblies/example_flow.dll' }
            )
        }
    )
}
'@
        Set-Content -LiteralPath (Join-Path $script:baselinePath 'alm-config.psd1') -Value $mappingConfig
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value $mappingConfig

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.ComponentUpdates.Status | Should -Contain 'UpdatesNotCompared'
        $report.DeploymentImpact.ComponentUpdates.Status | Should -Not -Contain 'Updated'
        $report.UnsupportedConfiguredComponents.Type | Should -Contain 'SolutionPackageMapping'
        $mappingIssue = @($report.UnsupportedConfiguredComponents | Where-Object Type -eq 'SolutionPackageMapping')
        $mappingIssue[0].Reason | Should -Match 'More than one configured solution mapping'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match 'More than one configured solution mapping covers this changed package file'
    }

    It 'compares managed solution root component IDs without exporting or writing' {
        $existingId = '11111111-1111-1111-1111-111111111111'
        $addedId = '22222222-2222-2222-2222-222222222222'
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components @(
            [pscustomobject]@{ Name = 'existing_flow'; Id = $existingId }
        )
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components @(
            [pscustomobject]@{ Name = 'existing_flow'; Id = $existingId }
            [pscustomobject]@{ Name = 'new_flow'; Id = $addedId }
        )
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true }
                }
                'solutioncomponent' {
                    return @(
                        [pscustomobject]@{ componenttype = 29; objectid = '11111111-1111-1111-1111-111111111111' }
                        [pscustomobject]@{ componenttype = 2; objectid = 'attribute-id' }
                    )
                }
                'msdyn_componentlayer' { return @() }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $reportText | Should -Match 'new_flow'
        $report.DeploymentImpact.Solutions[0].PossibleRisks.Kind | Should -Contain 'ComponentAddedByCandidate'
        $report.UnsupportedComponentTypes.TypeId | Should -Contain '2'
        $report.UnsupportedComponentTypes.TypeId | Should -Not -Contain '29'
        Should -Invoke Export-DataverseSolution -Times 0 -Exactly
        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        Should -Invoke Set-DataverseRecord -Times 0 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'does not report candidate live additions for managed component types without IDs' {
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components @('example_flow')
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components @('example_flow', 'new_flow')
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true }
                }
                'solutioncomponent' {
                    return @([pscustomobject]@{ componenttype = 29; objectid = '11111111-1111-1111-1111-111111111111' })
                }
                'msdyn_componentlayer' { return @() }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.Solutions[0].PossibleRisks.Kind | Should -Not -Contain 'ComponentAddedByCandidate'
        ($report.Solutions[0].UnsupportedComponentTypes | Where-Object TypeId -eq '29').Status | Should -Be 'NotComparedInLive'
        $report.ComponentTypeCoverage.TargetComparedCount | Should -Be 0
        $report.ComponentTypeCoverage.TargetUncomparedCount | Should -Be 3
        Should -Invoke Export-DataverseSolution -Times 0 -Exactly
    }

    It 'covers manifest component types beyond the Dataverse type catalog by generic identity' {
        $existingId = '33333333-3333-3333-3333-333333333333'
        $addedId = '44444444-4444-4444-4444-444444444444'
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components @(
            [pscustomobject]@{ Type = '98765'; Name = 'future_component'; Id = $existingId }
        )
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components @(
            [pscustomobject]@{ Type = '98765'; Name = 'future_component'; Id = $existingId }
            [pscustomobject]@{ Type = '98765'; Name = 'another_future_component'; Id = $addedId }
        )

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.ComponentTypeCatalog.TypeId | Should -Contain '98765'
        ($report.ComponentTypeCatalog | Where-Object TypeId -eq '98765').KnownToDataverse | Should -BeFalse
        $report.Solutions[0].PossibleRisks.Kind | Should -Contain 'ComponentAddedInCandidate'
        $report.ComponentMappings.TypeId | Should -Contain '98765'
        ($report.ComponentMappings | Where-Object { $_.TypeId -eq '98765' -and $_.ComponentName -eq 'another_future_component' } | Select-Object -First 1).IdentityStatus | Should -Be 'Comparable'
        ($report.ComponentMappings | Where-Object { $_.Source -eq 'Candidate' -and $_.TypeId -eq '98765' } | Select-Object -First 1).TargetComparisonStatus | Should -Be 'Compared'
        $report.ComponentTypeCoverage.TargetComparisonCoveragePercent | Should -Be 100
        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        Should -Invoke Set-DataverseRecord -Times 0 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'enriches entity roots from metadata and the msdyn component summaries' {
        $entityId = '55555555-5555-5555-5555-555555555555'
        $workflowId = '66666666-6666-6666-6666-666666666666'
        $attributeId = '77777777-7777-7777-7777-777777777777'
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components @(
            [pscustomobject]@{ Type = '1'; Name = 'contoso_widget'; Id = $entityId }
        )
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components @(
            [pscustomobject]@{ Type = '1'; Name = 'contoso_widget'; Id = $entityId }
            [pscustomobject]@{ Type = '29'; Name = 'contoso_workflow'; Id = $workflowId }
            [pscustomobject]@{ Type = '2'; Name = 'contoso_name'; Id = $attributeId }
        )
        Mock Get-DataverseEntityMetadata {
            return @(
                [pscustomobject]@{
                    LogicalName = 'contoso_widget'
                    MetadataId = $entityId
                    PrimaryNameAttribute = 'contoso_name'
                    PrimaryIdAttribute = 'contoso_widgetid'
                }
                [pscustomobject]@{
                    LogicalName = 'workflow'
                    PrimaryNameAttribute = 'name'
                    PrimaryIdAttribute = 'workflowid'
                }
                [pscustomobject]@{ LogicalName = 'msdyn_solutioncomponentcountsummary' }
                [pscustomobject]@{ LogicalName = 'msdyn_solutioncomponentsummary' }
            )
        }
        Mock Get-DataverseRecord {
            if ($null -ne $FetchXml) {
                throw 'Summary reads must use TableName and Columns rather than FetchXml with module 4.1.0.'
            }
            if ($null -ne $FilterValues) {
                $nonEmptyFilters = @($FilterValues | Where-Object { $null -ne $_ -and $_.Keys.Count -gt 0 })
                if ($nonEmptyFilters.Count -eq 0) {
                    throw 'Get-DataverseRecord rejects an empty FilterValues hashtable.'
                }
            }
            if ($TableName -eq 'msdyn_solutioncomponentcountsummary' -and $null -eq $FetchXml) {
                return @([pscustomobject]@{
                        msdyn_componenttype = [decimal]1
                        msdyn_componentlogicalname = 'entity'
                        msdyn_primaryentityname = 'contoso_widget'
                        msdyn_total = [decimal]1
                    }
                    [pscustomobject]@{
                        msdyn_componenttype = [decimal]29
                        msdyn_componentlogicalname = 'workflow'
                        msdyn_primaryentityname = 'workflow'
                        msdyn_total = [decimal]1
                    })
            }
            if ($FetchXml -match "entity name='msdyn_solutioncomponentcountsummary'") {
                return @([pscustomobject]@{
                        msdyn_componenttype = [decimal]1
                        msdyn_componentlogicalname = 'entity'
                        msdyn_primaryentityname = 'contoso_widget'
                        msdyn_total = [decimal]1
                    }
                    [pscustomobject]@{
                        msdyn_componenttype = [decimal]29
                        msdyn_componentlogicalname = 'workflow'
                        msdyn_primaryentityname = 'workflow'
                        msdyn_total = [decimal]1
                    })
            }
            if ($TableName -eq 'msdyn_solutioncomponentsummary' -and $null -eq $FetchXml) {
                return @([pscustomobject]@{
                        msdyn_componenttype = [decimal]1
                        msdyn_componenttypename = 'Entity'
                        msdyn_componentlogicalname = 'entity'
                        msdyn_primaryentityname = 'contoso_widget'
                        msdyn_primaryidattribute = 'contoso_widgetid'
                        msdyn_objectid = $entityId
                        msdyn_displayname = 'Widget'
                        msdyn_name = 'contoso_widget'
                    }
                    [pscustomobject]@{
                        msdyn_componenttype = [decimal]2
                        msdyn_componenttypename = 'Attribute'
                        msdyn_componentlogicalname = 'attribute'
                        msdyn_primaryentityname = 'contoso_widget'
                        msdyn_primaryidattribute = 'contoso_widgetid'
                        msdyn_objectid = $attributeId
                        msdyn_displayname = 'Name'
                        msdyn_name = 'contoso_name'
                    })
            }
            if ($FetchXml -match "entity name='msdyn_solutioncomponentsummary'") {
                return @([pscustomobject]@{
                        msdyn_componenttype = [decimal]1
                        msdyn_componenttypename = 'Entity'
                        msdyn_componentlogicalname = 'entity'
                        msdyn_primaryentityname = 'contoso_widget'
                        msdyn_primaryidattribute = 'contoso_widgetid'
                        msdyn_objectid = $entityId
                        msdyn_displayname = 'Widget'
                        msdyn_name = 'contoso_widget'
                    }
                    [pscustomobject]@{
                        msdyn_componenttype = [decimal]2
                        msdyn_componenttypename = 'Attribute'
                        msdyn_componentlogicalname = 'attribute'
                        msdyn_primaryentityname = 'contoso_widget'
                        msdyn_primaryidattribute = 'contoso_widgetid'
                        msdyn_objectid = $attributeId
                        msdyn_displayname = 'Name'
                        msdyn_name = 'contoso_name'
                    })
            }
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true }
                }
                'solutioncomponent' {
                    return @(
                        [pscustomobject]@{ componenttype = 1; objectid = $entityId }
                        [pscustomobject]@{ componenttype = 29; objectid = $workflowId }
                        [pscustomobject]@{ componenttype = 2; objectid = $attributeId }
                    )
                }
                'msdyn_componentlayer' { return @() }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.ComponentTypeCoverage.CountSummaryRows | Should -Be 2
        $mapping = $report.ComponentMappings | Where-Object { $_.Source -eq 'Candidate' -and $_.TypeId -eq '1' } | Select-Object -First 1
        $mapping.DataverseTable | Should -Be 'contoso_widget'
        $mapping.PrimaryNameAttribute | Should -Be 'contoso_name'
        $mapping.PrimaryIdAttribute | Should -Be 'contoso_widgetid'
        $mapping.MappingSource | Should -Be 'EntityMetadata'
        $mapping.MappingStatus | Should -Be 'Mapped'
        $mapping.RecordUrl | Should -Be "https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=contoso_widget&id=$entityId"
        $candidateWorkflow = $report.ComponentMappings |
            Where-Object { $_.Source -eq 'Candidate' -and $_.TypeId -eq '29' } |
            Select-Object -First 1
        $candidateWorkflow.RecordUrl | Should -Be "https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=workflow&id=$workflowId"
        $workflowRisk = $report.Solutions[0].PossibleRisks |
            Where-Object { $_.Kind -eq 'ComponentAddedInCandidate' -and $_.Name -eq 'contoso_workflow' } |
            Select-Object -First 1
        $workflowRisk.RecordUrl | Should -Be $candidateWorkflow.RecordUrl
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match "\[Open in Dataverse\]\(https://example\.crm\.dynamics\.com/main\.aspx\?pagetype=entityrecord&etn=contoso_widget&id=$entityId\)"
        $summary | Should -Match "\[Open in Dataverse\]\(https://example\.crm\.dynamics\.com/main\.aspx\?pagetype=entityrecord&etn=workflow&id=$workflowId\)"
        $attributeMapping = $report.ComponentMappings | Where-Object { $_.Source -eq 'Candidate' -and $_.TypeId -eq '2' } | Select-Object -First 1
        $attributeMapping.DataverseTable | Should -Be 'contoso_widget'
        $attributeMapping.PrimaryNameAttribute | Should -Be 'contoso_name'
        $attributeMapping.MappingSource | Should -Be 'msdyn_solutioncomponentsummary + EntityMetadata'
        $workflowMapping = $report.ComponentMappings | Where-Object { $_.Source -eq 'Candidate' -and $_.TypeId -eq '29' } | Select-Object -First 1
        $workflowMapping.DataverseTable | Should -Be 'workflow'
        $workflowMapping.PrimaryNameAttribute | Should -Be 'name'
        $workflowMapping.MappingSource | Should -Be 'msdyn_solutioncomponentcountsummary + EntityMetadata'
    }

    It 'continues when optional component summary tables cannot be read' {
        Mock Get-DataverseEntityMetadata {
            return @(
                [pscustomobject]@{ LogicalName = 'msdyn_solutioncomponentcountsummary' }
                [pscustomobject]@{ LogicalName = 'msdyn_solutioncomponentsummary' }
            )
        }
        Mock Get-DataverseRecord {
            if ($TableName -in @('msdyn_solutioncomponentcountsummary', 'msdyn_solutioncomponentsummary')) {
                throw 'LogicalName is required when entity id is not specified'
            }
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false }
                }
                'solutioncomponent' {
                    return @([pscustomobject]@{ componenttype = 29; objectid = 'component-id' })
                }
                'msdyn_componentlayer' { return @() }
                default { throw "Unexpected read query: $TableName" }
            }
        }
        Mock Write-Warning {}

        $oldGithubActions = $env:GITHUB_ACTIONS
        $oldTfBuild = $env:TF_BUILD
        try {
            $env:GITHUB_ACTIONS = $null
            $env:TF_BUILD = $null
            & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath
        }
        finally {
            $env:GITHUB_ACTIONS = $oldGithubActions
            $env:TF_BUILD = $oldTfBuild
        }

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.ComponentTypeCoverage.CountSummaryRows | Should -Be 0
        $report.ComponentTypeCoverage.InstanceSummaryRows | Should -Be 0
        $report.Solutions[0].PossibleRisks.Kind | Should -Contain 'ComponentAddedInCandidate'
        Should -Invoke Write-Warning -Times 2 -Exactly -ParameterFilter { $Message -match 'Optional component summary table' }
    }

    It 'maps canvas apps by ObjectTypeCode and other component types from solution definitions' {
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components @(
            [pscustomobject]@{ Type = '29'; Name = 'contoso_workflow'; Id = '77777777-7777-7777-7777-777777777777' }
            [pscustomobject]@{ Type = '300'; Name = 'contoso_canvasapp'; Id = '88888888-8888-8888-8888-888888888888' }
            [pscustomobject]@{ Type = '10780'; Name = 'contoso_customthing'; Id = '99999999-9999-9999-9999-999999999999' }
        )
        Mock Get-DataverseAttributeMetadata {
            [pscustomobject]@{
                OptionSet = [pscustomobject]@{
                    Options = @(
                        [pscustomobject]@{ Value = 29; Label = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Workflow' } } }
                        [pscustomobject]@{ Value = 300; Label = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Canvas App' } } }
                    )
                }
            }
        }
        Mock Get-DataverseEntityMetadata {
            return @(
                [pscustomobject]@{
                    LogicalName = 'canvasapp'
                    SchemaName = 'CanvasApp'
                    ObjectTypeCode = 300
                    PrimaryIdAttribute = 'canvasappid'
                    PrimaryNameAttribute = 'name'
                    DisplayName = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Canvas App' } }
                }
                [pscustomobject]@{
                    LogicalName = 'subscription'
                    SchemaName = 'Subscription'
                    ObjectTypeCode = 29
                    PrimaryIdAttribute = 'subscriptionid'
                    PrimaryNameAttribute = 'name'
                    DisplayName = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Subscription' } }
                }
                [pscustomobject]@{
                    LogicalName = 'customthing'
                    SchemaName = 'CustomThing'
                    ObjectTypeCode = 10780
                    PrimaryIdAttribute = 'customthingid'
                    PrimaryNameAttribute = 'name'
                }
                [pscustomobject]@{ LogicalName = 'solutioncomponentdefinition' }
            )
        }
        Mock Get-DataverseRecord {
            if ($null -ne $FetchXml) {
                throw 'Summary reads must use TableName and Columns rather than FetchXml with module 4.1.0.'
            }
            if ($null -ne $FilterValues) {
                $nonEmptyFilters = @($FilterValues | Where-Object { $null -ne $_ -and $_.Keys.Count -gt 0 })
                if ($nonEmptyFilters.Count -eq 0) {
                    throw 'Get-DataverseRecord rejects an empty FilterValues hashtable.'
                }
            }
            if ($TableName -eq 'solutioncomponentdefinition' -and $null -eq $FetchXml) {
                return @([pscustomobject]@{
                        solutioncomponenttype = 10780
                        objecttypecode = 10780
                        name = 'Custom Thing'
                        primaryentityname = 'customthing'
                        componentxpath = 'customthings/customthing'
                    })
            }
            if ($FetchXml -match "entity name='solutioncomponentdefinition'") {
                return @([pscustomobject]@{
                        solutioncomponenttype = 10780
                        objecttypecode = 10780
                        name = 'Custom Thing'
                        primaryentityname = 'customthing'
                        componentxpath = 'customthings/customthing'
                    })
            }
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true }
                }
                'solutioncomponent' { return @() }
                'msdyn_componentlayer' { return @() }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $canvasMapping = $report.ComponentMappings | Where-Object { $_.Source -eq 'Candidate' -and $_.TypeId -eq '300' } | Select-Object -First 1
        $canvasMapping.DataverseTable | Should -Be 'canvasapp'
        $canvasMapping.PrimaryIdAttribute | Should -Be 'canvasappid'
        $canvasMapping.PrimaryNameAttribute | Should -Be 'name'
        $canvasMapping.MappingSource | Should -Be 'componenttype + EntityMetadata.ObjectTypeCode'
        $unmatchedNumericMapping = $report.ComponentMappings | Where-Object { $_.Source -eq 'Candidate' -and $_.TypeId -eq '29' } | Select-Object -First 1
        $unmatchedNumericMapping.DataverseTable | Should -Be ''
        $unmatchedNumericMapping.MappingSource | Should -Be 'Manifest identity'
        $definitionMapping = $report.ComponentMappings | Where-Object { $_.Source -eq 'Candidate' -and $_.TypeId -eq '10780' } | Select-Object -First 1
        $definitionMapping.DataverseTable | Should -Be 'customthing'
        $definitionMapping.MappingSource | Should -Be 'solutioncomponentdefinition + EntityMetadata'
        $report.ComponentTypeCoverage.DefinitionRows | Should -Be 1
        ($report.ComponentTypeCatalog | Where-Object TypeId -eq '10780').Name | Should -Be 'Custom Thing'
        ($report.ComponentTypeCatalog | Where-Object TypeId -eq '10780').Sources | Should -Contain 'solutioncomponentdefinition'
    }

    It 'reports exact declarative data creates, updates and deletes without writing records' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; matchOn = @('contoso_name') }) }"
        $dataPath = Join-Path $script:candidatePath 'data/settings'
        New-Item -ItemType Directory -Path (Join-Path $dataPath 'deletions') -Force | Out-Null
        Mock Get-DataverseRecordsFolder {
            if ($deletions) {
                return @([pscustomobject]@{ contoso_name = 'removed' })
            }
            return @(
                [pscustomobject]@{ Id = 'candidate-existing'; contoso_name = 'existing'; contoso_value = 'new' }
                [pscustomobject]@{ Id = 'candidate-new'; contoso_name = 'new'; contoso_value = 'created' }
            )
        }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true }
                }
                'solutioncomponent' {
                    return @(
                        [pscustomobject]@{ componenttype = 29; objectid = 'component-id' }
                        [pscustomobject]@{ componenttype = 2; objectid = 'attribute-id' }
                    )
                }
                'msdyn_componentlayer' {
                    return [pscustomobject]@{ msdyn_componentid = 'component-id'; msdyn_solutioncomponentname = 'Example flow'; msdyn_solutionname = 'Active'; msdyn_order = 0 }
                }
                'contoso_setting' {
                    if ($InputObject.contoso_name -eq 'existing') {
                        return [pscustomobject]@{ Id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; contoso_name = 'existing'; contoso_value = 'old' }
                    }
                    if ($InputObject.contoso_name -eq 'removed') {
                        return [pscustomobject]@{ Id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'; contoso_name = 'removed'; contoso_value = 'old' }
                    }
                    return @()
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $data = $report.DeploymentImpact.Data
        $data.Status | Should -Be 'Assessed'
        $data.Counts.Create | Should -Be 1
        $data.Counts.Update | Should -Be 1
        $data.Counts.Delete | Should -Be 1
        $data.Operations.Operation | Should -Contain 'Create'
        $data.Operations.Operation | Should -Contain 'Update'
        $data.Operations.Operation | Should -Contain 'Delete'
        ($data.Operations | Where-Object Operation -eq 'Update').ChangedColumns | Should -Contain 'contoso_value'
        ($data.Operations | Where-Object Operation -eq 'Update').Record | Should -Be 'Id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        ($data.Operations | Where-Object Operation -eq 'Update').RecordUrl | Should -Be 'https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=contoso_setting&id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        ($data.Operations | Where-Object Operation -eq 'Delete').Record | Should -Be 'Id=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
        ($data.Operations | Where-Object Operation -eq 'Delete').RecordUrl | Should -Be 'https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=contoso_setting&id=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
        $createOperation = $data.Operations | Where-Object Operation -eq 'Create'
        $createRecordUrlProperty = $createOperation.PSObject.Properties['RecordUrl']
        $createRecordUrl = if ($null -ne $createRecordUrlProperty) { $createRecordUrlProperty.Value } else { $null }
        $createRecordUrl | Should -BeNullOrEmpty
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match 'Configuration data'
        $summary | Should -Match '\[Open in Dataverse\]\(https://example\.crm\.dynamics\.com/main\.aspx\?pagetype=entityrecord&etn=contoso_setting&id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa\)'
        $summary | Should -Match 'contoso_value'
        Should -Invoke Set-DataverseRecord -Times 0 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'honors noCreate and noUpdateColumns when classifying data impact' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; matchOn = @('contoso_name'); noCreate = `$true; noUpdateColumns = @('contoso_value') }) }"
        $dataPath = Join-Path $script:candidatePath 'data/settings'
        New-Item -ItemType Directory -Path $dataPath -Force | Out-Null
        Mock Get-DataverseRecordsFolder {
            return @(
                [pscustomobject]@{ contoso_name = 'existing'; contoso_value = 'candidate' }
                [pscustomobject]@{ contoso_name = 'new'; contoso_value = 'candidate' }
            )
        }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true }
                }
                'solutioncomponent' {
                    return @(
                        [pscustomobject]@{ componenttype = 29; objectid = 'component-id' }
                        [pscustomobject]@{ componenttype = 2; objectid = 'attribute-id' }
                    )
                }
                'msdyn_componentlayer' {
                    return [pscustomobject]@{ msdyn_componentid = 'component-id'; msdyn_solutioncomponentname = 'Example flow'; msdyn_solutionname = 'Active'; msdyn_order = 0 }
                }
                'contoso_setting' {
                    if ($InputObject.contoso_name -eq 'existing') {
                        return [pscustomobject]@{ Id = 'target-existing'; contoso_name = 'existing'; contoso_value = 'old' }
                    }
                    return @()
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $data = (Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json).DeploymentImpact.Data
        $data.Counts.Create | Should -Be 0
        $data.Counts.Update | Should -Be 0
        @($data.Operations).Count | Should -Be 0 -Because (ConvertTo-Json -InputObject $data.Operations -Depth 5 -Compress)
    }

    It 'treats explicitly false deployment switches as enabled create and update operations' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; matchOn = @('contoso_name'); noCreate = `$false; noUpdate = `$false; createOnly = `$false }) }"
        $dataPath = Join-Path $script:candidatePath 'data/settings'
        New-Item -ItemType Directory -Path $dataPath -Force | Out-Null
        Mock Get-DataverseRecordsFolder {
            return @(
                [pscustomobject]@{ contoso_name = 'existing'; contoso_value = 'candidate' }
                [pscustomobject]@{ contoso_name = 'new'; contoso_value = 'candidate' }
            )
        }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true }
                }
                'solutioncomponent' {
                    return @(
                        [pscustomobject]@{ componenttype = 29; objectid = 'component-id' }
                        [pscustomobject]@{ componenttype = 2; objectid = 'attribute-id' }
                    )
                }
                'msdyn_componentlayer' {
                    return [pscustomobject]@{ msdyn_componentid = 'component-id'; msdyn_solutioncomponentname = 'Example flow'; msdyn_solutionname = 'Active'; msdyn_order = 0 }
                }
                'contoso_setting' {
                    if ($InputObject.contoso_name -eq 'existing') {
                        return [pscustomobject]@{ Id = 'target-existing'; contoso_name = 'existing'; contoso_value = 'old' }
                    }
                    return @()
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $data = (Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json).DeploymentImpact.Data
        $data.Counts.Create | Should -Be 1
        $data.Counts.Update | Should -Be 1
    }

    It 'reports existing CreateOnly matches as unassessed while retaining new creates' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; matchOn = @('contoso_name'); deployParameters = @{ createOnly = `$true } }) }"
        $dataPath = Join-Path $script:candidatePath 'data/settings'
        New-Item -ItemType Directory -Path $dataPath -Force | Out-Null
        Mock Get-DataverseRecordsFolder {
            return @(
                [pscustomobject]@{ contoso_name = 'existing'; contoso_value = 'candidate' }
                [pscustomobject]@{ contoso_name = 'new'; contoso_value = 'candidate' }
            )
        }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true } }
                'solutioncomponent' { return @() }
                'msdyn_componentlayer' { return @() }
                'contoso_setting' {
                    if ($InputObject.contoso_name -eq 'existing') {
                        return [pscustomobject]@{ Id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; contoso_name = 'existing'; contoso_value = 'old' }
                    }
                    return @()
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $data = (Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json).DeploymentImpact.Data
        $data.Status | Should -Be 'PartiallyAssessed'
        $data.Counts.Create | Should -Be 1
        $data.Counts.Unassessed | Should -Be 1
        ($data.Operations | Where-Object Operation -eq 'Unassessed').Reason | Should -Match 'CreateOnly attempts to create'
    }

    It 'uses record IDs when match rules are absent and marks records without IDs unassessed' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; onDelete = 'delete' }) }"
        $dataPath = Join-Path $script:candidatePath 'data/settings'
        New-Item -ItemType Directory -Path (Join-Path $dataPath 'deletions') -Force | Out-Null
        Mock Get-DataverseRecordsFolder {
            if ($deletions) {
                return @([pscustomobject]@{ Id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'; contoso_name = 'removed' })
            }
            return @(
                [pscustomobject]@{ Id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; contoso_name = 'existing'; contoso_value = 'candidate' }
                [pscustomobject]@{ contoso_name = 'missing-id'; contoso_value = 'candidate' }
            )
        }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true } }
                'solutioncomponent' { return @() }
                'msdyn_componentlayer' { return @() }
                'contoso_setting' {
                    if ($null -eq $Id) { throw 'Expected an ID-based lookup.' }
                    if ([string]$Id -eq 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa') {
                        return [pscustomobject]@{ Id = $Id; contoso_name = 'existing'; contoso_value = 'old' }
                    }
                    if ([string]$Id -eq 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb') {
                        return [pscustomobject]@{ Id = $Id; contoso_name = 'removed' }
                    }
                    return @()
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $data = (Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json).DeploymentImpact.Data
        $data.Status | Should -Be 'PartiallyAssessed'
        $data.Counts.Update | Should -Be 1
        $data.Counts.Delete | Should -Be 1
        $data.Counts.Unassessed | Should -Be 1
        ($data.Operations | Where-Object Operation -eq 'Unassessed').Reason | Should -Match 'no Dataverse ID and no match rules'
        Should -Invoke Get-DataverseRecord -Times 2 -Exactly -ParameterFilter {
            $TableName -eq 'contoso_setting' -and $Id -is [guid] -and $null -eq $InputObject -and $null -eq $MatchOn
        }
    }

    It 'resolves configured lookup values against target alternate keys' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    data = @(
        @{
            tableName = 'contoso_setting'
            path = 'data/settings'
            matchOn = @('contoso_name')
            lookupColumns = @{ contoso_categoryid = 'contoso_name' }
        }
    )
}
'@
        New-Item -ItemType Directory -Path (Join-Path $script:candidatePath 'data/settings') -Force | Out-Null
        $unchangedLookupId = '11111111-1111-1111-1111-111111111111'
        $changedLookupId = '22222222-2222-2222-2222-222222222222'
        Mock Get-DataverseRecordsFolder {
            return @(
                [pscustomobject]@{ contoso_name = 'unchanged'; contoso_categoryid = 'hardware' }
                [pscustomobject]@{ contoso_name = 'changed'; contoso_categoryid = 'software' }
            )
        }
        Mock Get-DataverseEntityMetadata {
            switch ($EntityName) {
                'contoso_setting' {
                    return [pscustomobject]@{
                        LogicalName = 'contoso_setting'
                        PrimaryIdAttribute = 'contoso_settingid'
                        Attributes = @(
                            [pscustomobject]@{
                                LogicalName = 'contoso_categoryid'
                                AttributeTypeName = [pscustomobject]@{ Value = 'LookupType' }
                                Targets = @('contoso_category')
                            }
                        )
                    }
                }
                'contoso_category' {
                    return [pscustomobject]@{
                        LogicalName = 'contoso_category'
                        PrimaryIdAttribute = 'contoso_categoryid'
                        Attributes = @()
                    }
                }
                default { return @() }
            }
        }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true } }
                'solutioncomponent' { return @() }
                'msdyn_componentlayer' { return @() }
                'contoso_setting' {
                    if ($InputObject.contoso_name -eq 'unchanged') {
                        return [pscustomobject]@{
                            Id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
                            contoso_name = 'unchanged'
                            contoso_categoryid = [pscustomobject]@{ LogicalName = 'contoso_category'; Id = $unchangedLookupId }
                        }
                    }
                    if ($InputObject.contoso_name -eq 'changed') {
                        return [pscustomobject]@{
                            Id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
                            contoso_name = 'changed'
                            contoso_categoryid = [pscustomobject]@{ LogicalName = 'contoso_category'; Id = '33333333-3333-3333-3333-333333333333' }
                        }
                    }
                    return @()
                }
                'contoso_category' {
                    $lookupName = [string]$FilterValues[0]['contoso_name']
                    if ($lookupName -eq 'hardware') {
                        return [pscustomobject]@{ Id = $unchangedLookupId; contoso_name = $lookupName }
                    }
                    if ($lookupName -eq 'software') {
                        return [pscustomobject]@{ Id = $changedLookupId; contoso_name = $lookupName }
                    }
                    return @()
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $data = ($reportText | ConvertFrom-Json).DeploymentImpact.Data
        $data.Status | Should -Be 'Assessed'
        $data.Counts.Update | Should -Be 1
        $update = $data.Operations | Where-Object Operation -eq 'Update'
        $update.Record | Should -Be 'Id=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
        $update.ChangedColumns | Should -Contain 'contoso_categoryid'
        $reportText | Should -Not -Match 'hardware|software'
        Should -Invoke Get-DataverseRecord -Times 2 -Exactly -ParameterFilter { $TableName -eq 'contoso_category' }
    }

    It 'compares file attachment contents without reporting the contents or hashes' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; matchOn = @('contoso_name') })
}
'@
        $dataPath = Join-Path $script:candidatePath 'data/settings'
        New-Item -ItemType Directory -Path $dataPath -Force | Out-Null
        $sameFileId = '11111111-1111-1111-1111-111111111111'
        $changedFileId = '22222222-2222-2222-2222-222222222222'
        foreach ($file in @(
                [pscustomobject]@{ Id = $sameFileId; Content = 'same-private-file-content' }
                [pscustomobject]@{ Id = $changedFileId; Content = 'new-private-file-content' }
            )) {
            $fileDirectory = Join-Path (Join-Path $dataPath 'files') $file.Id
            New-Item -ItemType Directory -Path $fileDirectory -Force | Out-Null
            [System.IO.File]::WriteAllBytes((Join-Path $fileDirectory 'attachment.bin'), [System.Text.Encoding]::UTF8.GetBytes($file.Content))
        }
        Mock Get-DataverseRecordsFolder {
            return @(
                [pscustomobject]@{ contoso_name = 'unchanged'; documentfile = @{ Id = $sameFileId } }
                [pscustomobject]@{ contoso_name = 'changed'; documentfile = @{ Id = $changedFileId } }
            )
        }
        Mock Get-DataverseEntityMetadata {
            if ($EntityName -eq 'contoso_setting') {
                return [pscustomobject]@{
                    LogicalName = 'contoso_setting'
                    PrimaryIdAttribute = 'contoso_settingid'
                    Attributes = @(
                        [pscustomobject]@{
                            LogicalName = 'documentfile'
                            AttributeTypeName = [pscustomobject]@{ Value = 'FileType' }
                        }
                    )
                }
            }
            return @()
        }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true } }
                'solutioncomponent' { return @() }
                'msdyn_componentlayer' { return @() }
                'contoso_setting' {
                    if ($InputObject.contoso_name -eq 'unchanged') {
                        return [pscustomobject]@{ Id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; contoso_name = 'unchanged'; documentfile = @{ Id = '33333333-3333-3333-3333-333333333333' } }
                    }
                    if ($InputObject.contoso_name -eq 'changed') {
                        return [pscustomobject]@{ Id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'; contoso_name = 'changed'; documentfile = @{ Id = '44444444-4444-4444-4444-444444444444' } }
                    }
                    return @()
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }
        Mock Get-DataverseFileData {
            if ([string]$Id -eq 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa') {
                return [System.Text.Encoding]::UTF8.GetBytes('same-private-file-content')
            }
            if ([string]$Id -eq 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb') {
                return [System.Text.Encoding]::UTF8.GetBytes('old-private-file-content')
            }
            throw "Unexpected file download record ID: $Id"
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $data = ($reportText | ConvertFrom-Json).DeploymentImpact.Data
        $data.Status | Should -Be 'Assessed'
        $data.Counts.Update | Should -Be 1
        ($data.Operations | Where-Object Operation -eq 'Update').ChangedColumns | Should -Contain 'documentfile'
        $reportText | Should -Not -Match 'same-private-file-content|new-private-file-content|old-private-file-content|[A-F0-9]{64}'
        Should -Invoke Get-DataverseFileData -Times 2 -Exactly
    }

    It 'compares image contents without reporting the contents or hashes' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; matchOn = @('contoso_name') })
}
'@
        New-Item -ItemType Directory -Path (Join-Path $script:candidatePath 'data/settings') -Force | Out-Null
        $sameImage = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('same-private-image-content'))
        $changedImage = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('new-private-image-content'))
        Mock Get-DataverseRecordsFolder {
            return @(
                [pscustomobject]@{ contoso_name = 'unchanged'; entityimage = $sameImage }
                [pscustomobject]@{ contoso_name = 'changed'; entityimage = $changedImage }
            )
        }
        Mock Get-DataverseEntityMetadata {
            if ($EntityName -eq 'contoso_setting') {
                return [pscustomobject]@{
                    LogicalName = 'contoso_setting'
                    PrimaryIdAttribute = 'contoso_settingid'
                    Attributes = @(
                        [pscustomobject]@{
                            LogicalName = 'entityimage'
                            AttributeTypeName = [pscustomobject]@{ Value = 'ImageType' }
                        }
                    )
                }
            }
            return @()
        }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $true } }
                'solutioncomponent' { return @() }
                'msdyn_componentlayer' { return @() }
                'contoso_setting' {
                    if ($InputObject.contoso_name -eq 'unchanged') {
                        return [pscustomobject]@{
                            Id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
                            contoso_name = 'unchanged'
                            entityimage = [System.Text.Encoding]::UTF8.GetBytes('same-private-image-content')
                        }
                    }
                    if ($InputObject.contoso_name -eq 'changed') {
                        return [pscustomobject]@{
                            Id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
                            contoso_name = 'changed'
                            entityimage = [System.Text.Encoding]::UTF8.GetBytes('old-private-image-content')
                        }
                    }
                    return @()
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $data = ($reportText | ConvertFrom-Json).DeploymentImpact.Data
        $data.Status | Should -Be 'Assessed'
        $data.Counts.Update | Should -Be 1
        ($data.Operations | Where-Object Operation -eq 'Update').ChangedColumns | Should -Contain 'entityimage'
        $reportText | Should -Not -Match 'same-private-image-content|new-private-image-content|old-private-image-content|[A-F0-9]{64}'
        $reportText | Should -Not -Match $sameImage
        $reportText | Should -Not -Match $changedImage
    }

    It 'leaves custom deployment parameters unassessed without evaluating their values' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    data = @(
        @{
            tableName = 'contoso_setting'
        name = 'custom-parameters'
            path = 'data/custom'
            matchOn = @('contoso_name')
            deployParameters = @{ CustomMode = 'private-custom-parameter-value' }
        }
        @{
            tableName = 'contoso_setting'
        name = 'script-parameters'
            path = 'data/script'
            matchOn = @('contoso_name')
            deployParameters = @{ CustomMode = { throw 'script-executed-should-not-appear' } }
        }
    )
}
'@
        New-Item -ItemType Directory -Path (Join-Path $script:candidatePath 'data/custom') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $script:candidatePath 'data/script') -Force | Out-Null
        Mock Get-DataverseRecordsFolder {
            if ($InputPath -match 'data[\\/]custom$') {
                return @([pscustomobject]@{ contoso_name = 'custom-parameter-record' })
            }
            if ($InputPath -match 'data[\\/]script$') {
                return @([pscustomobject]@{ contoso_name = 'script-parameter-record' })
            }
            return @()
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $data = ($reportText | ConvertFrom-Json).DeploymentImpact.Data
        $data.Status | Should -Be 'PartiallyAssessed'
        $data.Counts.Unassessed | Should -Be 2
        $data.Operations.Reason | Should -Contain 'Custom deployParameters are not modeled: CustomMode.'
        $data.Operations.Reason | Should -Contain 'Deployment parameter scriptblocks are not executed or evaluated during read-only analysis.'
        $reportText | Should -Not -Match 'private-custom-parameter-value|script-executed-should-not-appear'
        Should -Invoke Get-DataverseRecord -Times 0 -Exactly -ParameterFilter { $TableName -eq 'contoso_setting' }
    }

    It 'does not execute custom data deletion scripts and reports their records as unassessed' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; matchOn = @('contoso_name'); onDelete = { throw 'Deletion hook was executed.' } }) }"
        $dataPath = Join-Path $script:candidatePath 'data/settings'
        New-Item -ItemType Directory -Path (Join-Path $dataPath 'deletions') -Force | Out-Null
        Mock Get-DataverseRecordsFolder {
            if ($deletions) { return @([pscustomobject]@{ contoso_name = 'removed' }) }
            return @()
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.Data.Status | Should -Be 'PartiallyAssessed'
        $report.DeploymentImpact.Data.Counts.Unassessed | Should -Be 1
        $report.DeploymentImpact.Data.Operations[0].Record | Should -Be 'contoso_name=removed'
        $report.UnsupportedConfiguredComponents.Type | Should -Contain 'DataDeletionHook'
        Should -Invoke Set-DataverseRecord -Times 0 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'compares configured deployment surfaces without exposing setting values' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value @'
@{
    solutions = @(
        @{
            name = 'Example'
            codeApps = @('apps/client')
            codeSites = @('sites/portal')
            mappings = @(@{ type = 'FileToFile'; source = 'app.js'; destination = 'WebResources/app.js' })
        }
    )
    classicPowerPagesSites = @(@{ name = 'classic-portal' })
    modules = @(@{ name = 'shared-network' })
    assets = @('scripts/seed.json')
    hooks = @{ preDeploy = @('hooks/pre.ps1'); dataMigrations = @(); postDeploy = @('hooks/post.ps1') }
    organizationSettings = @{
        maxactivebusinessprocessinstances = 'earlier-sensitive-setting-value'
        dynamicSetting = { throw 'Settings scriptblock was executed.' }
    }
    postDeployOrganizationSettings = @{ maxactivebusinessprocessinstances = 'candidate-sensitive-setting-value' }
}
'@
        Mock Get-DataverseOrganizationSettings {
            [pscustomobject]@{
                maxactivebusinessprocessinstances = 'running-sensitive-setting-value'
                dynamicSetting = 'running-value'
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $types = @($report.UnsupportedConfiguredComponents.Type)
        $types | Should -Contain 'CodeApp'
        $types | Should -Contain 'CodeSite'
        $types | Should -Not -Contain 'SolutionPackageMapping'
        $types | Should -Contain 'ClassicPowerPagesSite'
        $types | Should -Contain 'InfrastructureModule'
        $types | Should -Contain 'Asset'
        $types | Should -Contain 'DeploymentHook'
        $report.DeploymentImpact.Settings.Operations.Name | Should -Contain 'maxactivebusinessprocessinstances'
        $changedSetting = $report.DeploymentImpact.Settings.Operations | Where-Object Name -eq 'maxactivebusinessprocessinstances'
        $changedSetting.Source | Should -Be 'postDeployOrganizationSettings'
        $dynamicSetting = $report.DeploymentImpact.Settings.Operations | Where-Object Name -eq 'dynamicSetting'
        $dynamicSetting.Operation | Should -Be 'Unassessed'
        $report.UnsupportedConfiguredComponents.Type | Should -Contain 'OrganizationSetting'
        $reportText | Should -Not -Match 'candidate-sensitive-setting-value|running-sensitive-setting-value'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match 'Environment settings'
        $summary | Should -Match 'Other configured items'
        $summary | Should -Match '\| Organization setting \|'
        $summary | Should -Not -Match '\| (OrganizationSetting|SolutionPackageMapping|InfrastructureModule) \|'
        $summary | Should -Match 'hooks.preDeploy'
    }

    It 'compares organization setting values using the target value type' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); organizationSettings = @{ maxuploadfilesize = '5120'; iscustomcontrolsincanvasappsenabled = 'true' } }"
        Mock Get-DataverseOrganizationSettings {
            [pscustomobject]@{
                maxuploadfilesize = 5120
                iscustomcontrolsincanvasappsenabled = $true
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.Settings.Status | Should -Be 'Assessed'
        $report.DeploymentImpact.Settings.Operations | Should -BeNullOrEmpty
    }

    It 'marks organization setting values unassessed when they cannot be converted to the target type' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); organizationSettings = @{ maxuploadfilesize = 'not-a-number' } }"
        Mock Get-DataverseOrganizationSettings { [pscustomobject]@{ maxuploadfilesize = 5120 } }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $report.DeploymentImpact.Settings.Status | Should -Be 'PartiallyAssessed'
        $report.DeploymentImpact.Settings.Operations.Operation | Should -Be 'Unassessed'
        $report.DeploymentImpact.Settings.Operations.Reason | Should -Match 'could not be converted'
        $reportText | Should -Not -Match 'not-a-number|5120'
    }

    It 'lists SharePoint PnP templates without connecting to a SharePoint site' {
        $templateDirectory = Join-Path $script:candidatePath 'sharepoint/templates'
        New-Item -ItemType Directory -Path $templateDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $templateDirectory 'site.xml') -Value '<ProvisioningTemplate />'
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(); sharepointpnp = @{ sets = @(@{ name = 'portal'; path = 'sharepoint/templates' }) } }"

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $report.DeploymentImpact.SharePointPnP.Status | Should -Be 'NotCompared'
        $report.DeploymentImpact.SharePointPnP.Sets[0].Templates[0].Path | Should -Be 'sharepoint/templates/site.xml'
        $report.UnsupportedConfiguredComponents.Type | Should -Contain 'SharePointPnPTemplate'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match 'SharePoint templates'
        $summary | Should -Match 'sharepoint/templates/site.xml'
        $summary | Should -Match 'does not connect to SharePoint'
    }

    It 'compares Power Platform settings when the API is readable without exposing values' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); powerPlatformSettings = @{ sampleSetting = 'candidate-private-setting' } }"
        $savedIdentityEnvironment = @{
            AZURE_CLIENT_ID = [Environment]::GetEnvironmentVariable('AZURE_CLIENT_ID', 'Process')
            AZURE_TENANT_ID = [Environment]::GetEnvironmentVariable('AZURE_TENANT_ID', 'Process')
            AZURE_CLIENT_SECRET = [Environment]::GetEnvironmentVariable('AZURE_CLIENT_SECRET', 'Process')
        }
        try {
            $env:AZURE_CLIENT_ID = 'analysis-test-client-id'
            $env:AZURE_TENANT_ID = 'analysis-test-tenant-id'
            $env:AZURE_CLIENT_SECRET = 'analysis-test-client-secret'
            Mock Invoke-RestMethod {
                if ($Uri -like 'https://login.microsoftonline.com/*') {
                    return [pscustomobject]@{ access_token = 'analysis-test-token' }
                }
                if ($Uri -like '*environmentmanagement/environments[?]*') {
                    return [pscustomobject]@{
                        value = @([pscustomobject]@{
                                id = 'analysis-test-environment-id'
                                dataverseId = 'analysis-test-organization-id'
                            })
                    }
                }
                if ($Uri -like '*environmentmanagement/environments/analysis-test-environment-id/settings*') {
                    return [pscustomobject]@{
                        settings = [pscustomobject]@{ sampleSetting = 'running-private-setting' }
                    }
                }
                throw "Unexpected Power Platform API request: $Uri"
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $reportText = Get-Content -LiteralPath $script:reportPath -Raw
            $report = $reportText | ConvertFrom-Json
            $report.DeploymentImpact.Settings.Status | Should -Be 'Assessed'
            $report.DeploymentImpact.Settings.Operations.Name | Should -Contain 'sampleSetting'
            $reportText | Should -Not -Match 'candidate-private-setting|running-private-setting|analysis-test-token'
        }
        finally {
            foreach ($name in $savedIdentityEnvironment.Keys) {
                [Environment]::SetEnvironmentVariable($name, $savedIdentityEnvironment[$name], 'Process')
            }
        }
    }

    It 'reports Power Platform settings as unassessed when settings read access is denied' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); powerPlatformSettings = @{ sampleSetting = 'candidate-private-setting' } }"
        $savedIdentityEnvironment = @{
            AZURE_CLIENT_ID = [Environment]::GetEnvironmentVariable('AZURE_CLIENT_ID', 'Process')
            AZURE_TENANT_ID = [Environment]::GetEnvironmentVariable('AZURE_TENANT_ID', 'Process')
            AZURE_CLIENT_SECRET = [Environment]::GetEnvironmentVariable('AZURE_CLIENT_SECRET', 'Process')
        }
        try {
            $env:AZURE_CLIENT_ID = 'analysis-test-client-id'
            $env:AZURE_TENANT_ID = 'analysis-test-tenant-id'
            $env:AZURE_CLIENT_SECRET = 'analysis-test-client-secret'
            Mock Invoke-RestMethod {
                if ($Uri -like 'https://login.microsoftonline.com/*') {
                    return [pscustomobject]@{ access_token = 'analysis-test-token' }
                }
                if ($Uri -like '*environmentmanagement/environments[?]*') {
                    return [pscustomobject]@{
                        value = @([pscustomobject]@{
                                id = 'analysis-test-environment-id'
                                dataverseId = 'analysis-test-organization-id'
                            })
                    }
                }
                if ($Uri -like '*environmentmanagement/environments/analysis-test-environment-id/settings*') {
                    $exception = [System.Exception]::new('Forbidden')
                    Add-Member -InputObject $exception -MemberType NoteProperty -Name Response -Value ([pscustomobject]@{ StatusCode = 403 })
                    throw $exception
                }
                throw "Unexpected Power Platform API request: $Uri"
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $reportText = Get-Content -LiteralPath $script:reportPath -Raw
            $report = $reportText | ConvertFrom-Json
            $report.DeploymentImpact.Settings.Status | Should -Be 'PartiallyAssessed'
            $report.DeploymentImpact.Settings.Operations.Operation | Should -Be 'Unassessed'
            $report.DeploymentImpact.Settings.Operations.Reason | Should -Match 'EnvironmentManagement.Settings.Read'
            $reportText | Should -Not -Match 'candidate-private-setting|analysis-test-token'
        }
        finally {
            foreach ($name in $savedIdentityEnvironment.Keys) {
                [Environment]::SetEnvironmentVariable($name, $savedIdentityEnvironment[$name], 'Process')
            }
        }
    }

    It 'compares environment-variable and connection-reference runtime values without reporting them' {
        $savedEnvironmentVariable = [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_secret', 'Process')
        $savedConnectionReference = [Environment]::GetEnvironmentVariable('DataverseConnRef_contoso_sharedconnection', 'Process')
        $savedReferencesJson = $env:DATAVERSE_CONNECTION_REFS
        try {
            [Environment]::SetEnvironmentVariable('DataverseEnvVar_contoso_secret', 'candidate-secret-value', 'Process')
            [Environment]::SetEnvironmentVariable('DataverseConnRef_contoso_sharedconnection', $null, 'Process')
            $env:DATAVERSE_CONNECTION_REFS = '{"contoso_sharedconnection":"candidate-connection-id"}'
            Mock Get-DataverseRecord {
                switch ($TableName) {
                    'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                    'solutioncomponent' { return @() }
                    'environmentvariabledefinition' { return [pscustomobject]@{ environmentvariabledefinitionid = 'env-definition-id'; schemaname = 'contoso_secret'; defaultvalue = 'candidate-secret-value'; type = 100000000 } }
                    'environmentvariablevalue' { return [pscustomobject]@{ environmentvariablevalueid = 'env-value-id'; environmentvariabledefinitionid = [pscustomobject]@{ Id = 'env-definition-id'; LogicalName = 'environmentvariabledefinition' }; schemaname = 'contoso_secret'; value = 'running-secret-value' } }
                    'connectionreference' { return [pscustomobject]@{ connectionreferenceid = 'connection-ref-id'; connectionreferencelogicalname = 'contoso_sharedconnection'; connectionid = 'running-connection-id'; connectorid = 'connector-id' } }
                    default { throw "Unexpected read query: $TableName" }
                }
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $reportText = Get-Content -LiteralPath $script:reportPath -Raw
            $report = $reportText | ConvertFrom-Json
            @($report.DeploymentImpact.RuntimeValues.Operations | Where-Object Operation -eq 'Update').Count | Should -Be 2
            $report.DeploymentImpact.RuntimeValues.Operations.Name | Should -Contain 'contoso_secret'
            $report.DeploymentImpact.RuntimeValues.Operations.Name | Should -Contain 'contoso_sharedconnection'
            $reportText | Should -Not -Match 'candidate-secret-value|running-secret-value|candidate-connection-id|running-connection-id'
        }
        finally {
            if ($null -eq $savedEnvironmentVariable) { Remove-Item Env:DataverseEnvVar_contoso_secret -ErrorAction SilentlyContinue }
            else { $env:DataverseEnvVar_contoso_secret = $savedEnvironmentVariable }
            if ($null -eq $savedConnectionReference) { Remove-Item Env:DataverseConnRef_contoso_sharedconnection -ErrorAction SilentlyContinue }
            else { $env:DataverseConnRef_contoso_sharedconnection = $savedConnectionReference }
            if ($null -eq $savedReferencesJson) { Remove-Item Env:DATAVERSE_CONNECTION_REFS -ErrorAction SilentlyContinue }
            else { $env:DATAVERSE_CONNECTION_REFS = $savedReferencesJson }
        }
    }

    It 'reports invalid and missing required environment-variable values from candidate definitions without exposing values' {
        $savedEnvironmentVariable = [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_url', 'Process')
        $savedRequiredVariable = [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_required', 'Process')
        try {
            $config = '{"control":{"customerrormessage":"Enter a valid site URL"},"validation":{"regex":"^https://[a-z0-9-]+\\.example\\.invalid/sites/[^/]+$"}}'
            $definitionXml = @"
<environmentvariabledefinition schemaname="contoso_url">
  <displayname default="Site URL" />
  <inputcontrolconfig>$([System.Security.SecurityElement]::Escape($config))</inputcontrolconfig>
  <isrequired>1</isrequired>
</environmentvariabledefinition>
"@
            New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components @('example_flow') -Content 'candidate' -PackageFiles @{
                'Entities/environmentvariabledefinition/contoso_url/environmentvariabledefinition.xml' = $definitionXml
                'Entities/environmentvariabledefinition/contoso_required/environmentvariabledefinition.xml' = '<environmentvariabledefinition schemaname="contoso_required"><isrequired>1</isrequired></environmentvariabledefinition>'
            }
            [Environment]::SetEnvironmentVariable('DataverseEnvVar_contoso_url', 'bad-secret-value', 'Process')
            Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_required' -ErrorAction SilentlyContinue
            Mock Get-DataverseRecord {
                switch ($TableName) {
                    'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                    'solutioncomponent' { return @() }
                    'environmentvariabledefinition' {
                        return @(
                            [pscustomobject]@{ environmentvariabledefinitionid = 'd-url'; schemaname = 'contoso_url'; defaultvalue = ''; type = 100000000; isrequired = 1 }
                            [pscustomobject]@{ environmentvariabledefinitionid = 'd-required'; schemaname = 'contoso_required'; defaultvalue = ''; type = 100000000; isrequired = 1 }
                        )
                    }
                    'environmentvariablevalue' { return @() }
                    'connectionreference' { return @() }
                    default { throw "Unexpected read query: $TableName" }
                }
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $reportText = Get-Content -LiteralPath $script:reportPath -Raw
            $report = $reportText | ConvertFrom-Json
            $operations = @($report.DeploymentImpact.RuntimeValues.Operations)
            $invalid = $operations | Where-Object { $_.Name -eq 'contoso_url' }
            $invalid.Operation | Should -Be 'Invalid'
            $invalid.Reason | Should -Match 'Enter a valid site URL'
            $missing = $operations | Where-Object { $_.Name -eq 'contoso_required' }
            $missing.Operation | Should -Be 'Missing'
            $missing.Reason | Should -Match 'DataverseEnvVar_contoso_required'
            $reportText | Should -Not -Match 'bad-secret-value'
        }
        finally {
            if ($null -eq $savedEnvironmentVariable) { Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_url' -ErrorAction SilentlyContinue } else { $env:DataverseEnvVar_contoso_url = $savedEnvironmentVariable }
            if ($null -eq $savedRequiredVariable) { Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_required' -ErrorAction SilentlyContinue } else { $env:DataverseEnvVar_contoso_required = $savedRequiredVariable }
        }
    }

    It 'reports unreadable candidate solution packages as unassessed environment-variable metadata' {
        $savedEnvironmentVariable = [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_secret', 'Process')
        try {
            Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }, @{ name = 'Broken' }) }"
            [Environment]::SetEnvironmentVariable('DataverseEnvVar_contoso_secret', 'candidate-secret-value', 'Process')
            Mock Get-DataverseRecord {
                switch ($TableName) {
                    'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                    'solutioncomponent' { return @() }
                    'environmentvariabledefinition' { return [pscustomobject]@{ environmentvariabledefinitionid = 'env-definition-id'; schemaname = 'contoso_secret'; defaultvalue = ''; type = 100000000 } }
                    'environmentvariablevalue' { return @() }
                    'connectionreference' { return @() }
                    default { throw "Unexpected read query: $TableName" }
                }
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $reportText = Get-Content -LiteralPath $script:reportPath -Raw
            $report = $reportText | ConvertFrom-Json
            $report.DeploymentImpact.RuntimeValues.Status | Should -Be 'PartiallyAssessed'
            $report.UnsupportedConfiguredComponents.Type | Should -Contain 'EnvironmentVariablePackage'
            $packageItem = $report.UnsupportedConfiguredComponents | Where-Object Type -eq 'EnvironmentVariablePackage' | Select-Object -First 1
            $packageItem.Name | Should -Be 'Broken'
            $packageItem.Reason | Should -Match 'could not be read'
            $reportText | Should -Not -Match 'candidate-secret-value'
        }
        finally {
            if ($null -eq $savedEnvironmentVariable) { Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_secret' -ErrorAction SilentlyContinue } else { $env:DataverseEnvVar_contoso_secret = $savedEnvironmentVariable }
        }
    }

    It 'reports an invalid proposed value against a package definition when the target definition is absent' {
        $savedEnvironmentVariable = [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_newurl', 'Process')
        try {
            $config = '{"control":{"customerrormessage":"Enter a valid new URL"},"validation":{"regex":"^https://[a-z0-9-]+\\.example\\.invalid/sites/[^/]+$"}}'
            $definitionXml = @"
<environmentvariabledefinition schemaname="contoso_newurl">
  <inputcontrolconfig>$([System.Security.SecurityElement]::Escape($config))</inputcontrolconfig>
  <isrequired>1</isrequired>
</environmentvariabledefinition>
"@
            New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components @('example_flow') -Content 'candidate' -PackageFiles @{
                'Entities/environmentvariabledefinition/contoso_newurl/environmentvariabledefinition.xml' = $definitionXml
            }
            [Environment]::SetEnvironmentVariable('DataverseEnvVar_contoso_newurl', 'bad-secret-value', 'Process')
            Mock Get-DataverseRecord {
                switch ($TableName) {
                    'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                    'solutioncomponent' { return @() }
                    'environmentvariabledefinition' { return @() }
                    'environmentvariablevalue' { return @() }
                    'connectionreference' { return @() }
                    default { throw "Unexpected read query: $TableName" }
                }
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $reportText = Get-Content -LiteralPath $script:reportPath -Raw
            $report = $reportText | ConvertFrom-Json
            $operation = @($report.DeploymentImpact.RuntimeValues.Operations | Where-Object Name -eq 'contoso_newurl' | Select-Object -First 1)
            $operation.Operation | Should -Be 'Invalid'
            $operation.Reason | Should -Match 'Enter a valid new URL'
            $reportText | Should -Not -Match 'bad-secret-value'
        }
        finally {
            if ($null -eq $savedEnvironmentVariable) { Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_newurl' -ErrorAction SilentlyContinue } else { $env:DataverseEnvVar_contoso_newurl = $savedEnvironmentVariable }
        }
    }

    It 'compares connection-reference lookup wrappers using their IDs' {
        $savedReferencesJson = $env:DATAVERSE_CONNECTION_REFS
        $savedLegacyReferencesJson = $env:DATAVERSE_CONN_REFS
        try {
            $env:DATAVERSE_CONNECTION_REFS = '{"contoso_sharedconnection":"running-connection-id"}'
            Remove-Item Env:DATAVERSE_CONN_REFS -ErrorAction SilentlyContinue
            Mock Get-DataverseRecord {
                switch ($TableName) {
                    'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                    'solutioncomponent' { return @() }
                    'connectionreference' {
                        return [pscustomobject]@{
                            connectionreferenceid = 'connection-ref-id'
                            connectionreferencelogicalname = 'contoso_sharedconnection'
                            connectionid = [pscustomobject]@{ Id = 'running-connection-id' }
                            connectorid = 'connector-id'
                        }
                    }
                    default { throw "Unexpected read query: $TableName" }
                }
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
            $report.DeploymentImpact.RuntimeValues.Status | Should -Be 'Assessed'
            @($report.DeploymentImpact.RuntimeValues.Operations).Count | Should -Be 0
        }
        finally {
            if ($null -eq $savedReferencesJson) { Remove-Item Env:DATAVERSE_CONNECTION_REFS -ErrorAction SilentlyContinue }
            else { $env:DATAVERSE_CONNECTION_REFS = $savedReferencesJson }
            if ($null -eq $savedLegacyReferencesJson) { Remove-Item Env:DATAVERSE_CONN_REFS -ErrorAction SilentlyContinue }
            else { $env:DATAVERSE_CONN_REFS = $savedLegacyReferencesJson }
        }
    }

    It 'reports an update when a target connection reference has a null connection ID' {
        $savedReferencesJson = $env:DATAVERSE_CONNECTION_REFS
        $savedLegacyReferencesJson = $env:DATAVERSE_CONN_REFS
        try {
            $env:DATAVERSE_CONNECTION_REFS = '{"contoso_sharedconnection":"candidate-connection-id"}'
            Remove-Item Env:DATAVERSE_CONN_REFS -ErrorAction SilentlyContinue
            Mock Get-DataverseRecord {
                switch ($TableName) {
                    'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                    'solutioncomponent' { return @() }
                    'connectionreference' {
                        return [pscustomobject]@{
                            connectionreferenceid = 'connection-ref-id'
                            connectionreferencelogicalname = 'contoso_sharedconnection'
                            connectionid = $null
                            connectorid = 'connector-id'
                        }
                    }
                    default { throw "Unexpected read query: $TableName" }
                }
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $reportText = Get-Content -LiteralPath $script:reportPath -Raw
            $report = $reportText | ConvertFrom-Json
            $report.DeploymentImpact.RuntimeValues.Status | Should -Be 'Assessed'
            $report.DeploymentImpact.RuntimeValues.Operations.Operation | Should -Be 'Update'
            $reportText | Should -Not -Match 'candidate-connection-id'
        }
        finally {
            if ($null -eq $savedReferencesJson) { Remove-Item Env:DATAVERSE_CONNECTION_REFS -ErrorAction SilentlyContinue }
            else { $env:DATAVERSE_CONNECTION_REFS = $savedReferencesJson }
            if ($null -eq $savedLegacyReferencesJson) { Remove-Item Env:DATAVERSE_CONN_REFS -ErrorAction SilentlyContinue }
            else { $env:DATAVERSE_CONN_REFS = $savedLegacyReferencesJson }
        }
    }

    It 'resolves conflicting connection-reference inputs with the same JSON precedence as DEPLOY' {
        $savedConnectionReference = [Environment]::GetEnvironmentVariable('DataverseConnRef_contoso_sharedconnection', 'Process')
        $savedReferencesJson = $env:DATAVERSE_CONNECTION_REFS
        $savedLegacyReferencesJson = $env:DATAVERSE_CONN_REFS
        try {
            [Environment]::SetEnvironmentVariable('DataverseConnRef_contoso_sharedconnection', 'prefixed-connection-id', 'Process')
            $env:DATAVERSE_CONNECTION_REFS = '{"contoso_sharedconnection":"json-connection-id"}'
            Remove-Item Env:DATAVERSE_CONN_REFS -ErrorAction SilentlyContinue
            Mock Get-DataverseRecord {
                switch ($TableName) {
                    'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                    'solutioncomponent' { return @() }
                    'connectionreference' {
                        return [pscustomobject]@{
                            connectionreferenceid = 'connection-ref-id'
                            connectionreferencelogicalname = 'contoso_sharedconnection'
                            connectionid = 'json-connection-id'
                            connectorid = 'connector-id'
                        }
                    }
                    default { throw "Unexpected read query: $TableName" }
                }
            }

            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

            $reportText = Get-Content -LiteralPath $script:reportPath -Raw
            $report = $reportText | ConvertFrom-Json
            $report.DeploymentImpact.RuntimeValues.Status | Should -Be 'Assessed'
            @($report.DeploymentImpact.RuntimeValues.Operations).Count | Should -Be 0
            $reportText | Should -Not -Match 'json-connection-id|prefixed-connection-id'
        }
        finally {
            if ($null -eq $savedConnectionReference) { Remove-Item Env:DataverseConnRef_contoso_sharedconnection -ErrorAction SilentlyContinue }
            else { [Environment]::SetEnvironmentVariable('DataverseConnRef_contoso_sharedconnection', $savedConnectionReference, 'Process') }
            if ($null -eq $savedReferencesJson) { Remove-Item Env:DATAVERSE_CONNECTION_REFS -ErrorAction SilentlyContinue }
            else { $env:DATAVERSE_CONNECTION_REFS = $savedReferencesJson }
            if ($null -eq $savedLegacyReferencesJson) { Remove-Item Env:DATAVERSE_CONN_REFS -ErrorAction SilentlyContinue }
            else { $env:DATAVERSE_CONN_REFS = $savedLegacyReferencesJson }
        }
    }

    It 'reports Code App package file updates against the live exported solution' {
        $component = @(@{ Type = '300'; Id = 'canvas-app-id'; Name = 'example_codeapp' })
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components $component -PackageFiles @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'baseline app content' }
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components $component -PackageFiles @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'candidate app content' }
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; deployUnmanaged = `$true; codeApps = @('apps/client') }) }"
        Mock Export-DataverseSolution {
            New-AnalysisTestPackage -Path $OutFile -Version '1.0.1.0' -Components $component -PackageFiles @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'baseline app content' }
        }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $report.DeploymentImpact.CodeApps.Status | Should -Be 'Assessed'
        $report.DeploymentImpact.CodeApps.Operations.Operation | Should -Be 'Update'
        $report.DeploymentImpact.CodeApps.Operations.Path | Should -Be 'CanvasApps/example_CodeAppPackages/app.js'
        $report.DeploymentImpact.CodeApps.Operations.ComparisonBasis | Should -Be 'Live target package'
        $reportText | Should -Not -Match 'baseline app content|candidate app content'
    }

    It 'marks PAC-published Code App files unassessed instead of comparing solution packages' {
        $component = @(@{ Type = '300'; Id = 'canvas-app-id'; Name = 'example_codeapp' })
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components $component -PackageFiles @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'baseline app content' }
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components $component -PackageFiles @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'candidate app content' }
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; codeApps = @('apps/client'); codeAppPublishMethod = 'pac' }) }"
        Mock Export-DataverseSolution {
            New-AnalysisTestPackage -Path $OutFile -Version '1.0.1.0' -Components $component -PackageFiles @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'baseline app content' }
        }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $report.DeploymentImpact.CodeApps.Status | Should -Be 'NotAssessed'
        $report.DeploymentImpact.CodeApps.Operations | Should -BeNullOrEmpty
        $report.UnsupportedConfiguredComponents.Type | Should -Contain 'CodeApp'
        $report.UnsupportedConfiguredComponents.Name | Should -Contain 'apps/client'
        $reportText | Should -Not -Match 'candidate app content|baseline app content'
    }

    It 'uses the last deployed package when the solution is not installed' {
        $component = @(@{ Type = '300'; Id = 'canvas-app-id'; Name = 'example_codeapp' })
        New-AnalysisTestArtifact -Path $script:baselinePath -Version '1.0.0.0' -Components $component -PackageFiles @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'baseline app content' }
        New-AnalysisTestArtifact -Path $script:candidatePath -Version '1.1.0.0' -Components $component -PackageFiles @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'candidate app content' }
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; codeApps = @('apps/client') }) }"
        Mock Get-DataverseRecord { return @() }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.CodeApps.Status | Should -Be 'PartiallyAssessed'
        $report.DeploymentImpact.CodeApps.Operations.Path | Should -Be 'CanvasApps/example_CodeAppPackages/app.js'
        $report.DeploymentImpact.CodeApps.Operations.ComparisonBasis | Should -Be 'Last deployed BUILD package'
        $report.UnsupportedConfiguredComponents.Type | Should -Contain 'CodeApp'
        $report.UnsupportedConfiguredComponents.Name | Should -Contain 'apps/client'
        Should -Invoke Export-DataverseSolution -Times 0 -Exactly
    }

    It 'treats empty Code Apps configuration as not configured' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; codeApps = @() }) }"

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.CodeApps.Status | Should -Be 'NotConfigured'
        $report.UnsupportedConfiguredComponents.Type | Should -Not -Contain 'CodeApp'
    }

    It 'inventories CMR apps, process activation and other uncompared deployment steps' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value @'
@{
    solutions = @(
        @{
            name = 'Example'
            managedIdentities = @(@{ name = 'example_identity' })
        }
    )
    cmrApps = @(
        @{
            key = 'contacts'
            sourceNamePattern = '^Contacts$'
            displayName = 'Contacts (ALM4Dataverse)'
            deploymentMode = 'artifact'
        }
    )
}
'@

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $types = @($report.UnsupportedConfiguredComponents.Type)
        $types | Should -Contain 'CmrApp'
        $types | Should -Contain 'ProcessOwnership'
        $types | Should -Contain 'ManagedIdentity'
        $types | Should -Contain 'PublishCustomizations'
        $types | Should -Contain 'SolutionImportMode'
        $cmrItem = @($report.UnsupportedConfiguredComponents | Where-Object Type -eq 'CmrApp')[0]
        $cmrItem.Name | Should -Be 'Contacts (ALM4Dataverse)'
        $cmrItem.Reason | Should -Match 'outside Dataverse'
        $report.DeploymentImpact.Status | Should -Be 'PartiallyAssessed'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match '\| CMR app \|'
        $summary | Should -Match '\| Process ownership and activation \|'
    }

    It 'compares deployment hook files without executing hook code' {
        $baselineHookPath = Join-Path $script:baselinePath 'hooks'
        $candidateHookPath = Join-Path $script:candidatePath 'hooks'
        New-Item -ItemType Directory -Path $baselineHookPath -Force | Out-Null
        New-Item -ItemType Directory -Path $candidateHookPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $baselineHookPath 'pre.ps1') -Value 'Write-Output "baseline hook content"'
        Set-Content -LiteralPath (Join-Path $candidateHookPath 'pre.ps1') -Value @'
param([hashtable]$Context)
New-Item -LiteralPath (Join-Path $PSScriptRoot 'hook-ran.txt') -Force | Out-Null
throw 'Hook code was executed.'
'@
        Set-Content -LiteralPath (Join-Path $baselineHookPath 'removed.ps1') -Value 'Write-Output "removed hook"'
        Set-Content -LiteralPath (Join-Path $candidateHookPath 'added.ps1') -Value 'Write-Output "added hook"'
        Set-Content -LiteralPath (Join-Path $script:baselinePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); hooks = @{ preDeploy = @('hooks/pre.ps1', 'hooks/removed.ps1') } }"
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); hooks = @{ preDeploy = @('hooks/pre.ps1', 'hooks/added.ps1') } }"

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.Hooks.Status | Should -Be 'PartiallyAssessed'
        $operations = @($report.DeploymentImpact.Hooks.Operations)
        ($operations | Where-Object Path -eq 'hooks/pre.ps1').Change | Should -Be 'Changed'
        ($operations | Where-Object Path -eq 'hooks/added.ps1').Change | Should -Be 'Added'
        ($operations | Where-Object Path -eq 'hooks/removed.ps1').Change | Should -Be 'Removed'
        $operations.Effect | Should -Not -Contain 'Assessed'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match '### Deployment hooks'
        $summary | Should -Match 'Hook effects are \*\*not assessed\*\*'
        $summary | Should -Match 'hooks/pre\.ps1'
        Test-Path -LiteralPath (Join-Path $candidateHookPath 'hook-ran.txt') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $baselineHookPath 'hook-ran.txt') | Should -BeFalse
    }

    It 'reports hook skip marker changes and hooks skipped when Dataverse is disabled' {
        $baselineHookPath = Join-Path $script:baselinePath 'hooks'
        $candidateHookPath = Join-Path $script:candidatePath 'hooks'
        New-Item -ItemType Directory -Path $baselineHookPath, $candidateHookPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $baselineHookPath 'pre.ps1') -Value 'Write-Output "same hook"'
        Set-Content -LiteralPath (Join-Path $candidateHookPath 'pre.ps1') -Value 'Write-Output "same hook"'
        Set-Content -LiteralPath (Join-Path $script:baselinePath 'alm-config.psd1') -Value "@{ requiresDataverse = `$false; hooks = @{ preDeploy = @('hooks/pre.ps1') } }"
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ requiresDataverse = `$false; hooks = @{ preDeploy = @(@{ path = 'hooks/pre.ps1'; skipWhenDataverseDisabled = `$true }) } }"

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $operation = @($report.DeploymentImpact.Hooks.Operations | Where-Object Path -eq 'hooks/pre.ps1')[0]
        $operation.Change | Should -Be 'Changed'
        $operation.Reason | Should -Match 'skips this hook because requiresDataverse is \$false'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match 'skips this hook because requiresDataverse'
    }

    It 'leaves hook file comparison unassessed without a last deployed build' {
        $candidateHookPath = Join-Path $script:candidatePath 'hooks'
        New-Item -ItemType Directory -Path $candidateHookPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $candidateHookPath 'post.ps1') -Value 'Write-Output "post hook"'
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); hooks = @{ postDeploy = @('hooks/post.ps1') } }"

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.Hooks.Status | Should -Be 'NotAssessed'
        $report.DeploymentImpact.Hooks.Reason | Should -Match 'No last deployed build'
        $report.UnsupportedConfiguredComponents.Type | Should -Contain 'DeploymentHook'
    }

    It 'keeps the aggregate assessment partial when a hook is removed without an inventory entry' {
        $baselineRoot = Join-Path $TestDrive 'hook-only-baseline'
        $candidateRoot = Join-Path $TestDrive 'hook-only-candidate'
        New-Item -ItemType Directory -Path (Join-Path $baselineRoot 'hooks') -Force | Out-Null
        New-Item -ItemType Directory -Path $candidateRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $baselineRoot 'hooks/removed.ps1') -Value 'Write-Output "removed hook"'
        Set-Content -LiteralPath (Join-Path $baselineRoot 'alm-config.psd1') -Value "@{ solutions = @(); hooks = @{ postDeploy = @('hooks/removed.ps1') } }"
        Set-Content -LiteralPath (Join-Path $candidateRoot 'alm-config.psd1') -Value "@{ solutions = @(); hooks = @{ postDeploy = @() } }"

        & $script:analysisScript -BaselineArtifactsPath $baselineRoot -CandidateArtifactsPath $candidateRoot -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.Hooks.Status | Should -Be 'PartiallyAssessed'
        $report.DeploymentImpact.Hooks.Operations[0].Change | Should -Be 'Removed'
        @($report.UnsupportedConfiguredComponents) | Should -BeNullOrEmpty
        $report.DeploymentImpact.Status | Should -Be 'PartiallyAssessed'
    }

    It 'reports configured sites as unassessed when read-only downloads are unavailable' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value @'
@{
            solutions = @(@{ name = 'Example'; codeSites = @('sites/code') })
            classicPowerPagesSites = @(@{ name = 'classic-portal'; path = 'sites/classic'; websiteId = '12345678-1234-1234-1234-123456789012' })
}
'@
        $codeSitePath = Join-Path $script:candidatePath 'sites/code'
        $classicSitePath = Join-Path $script:candidatePath 'sites/classic'
        New-Item -ItemType Directory -Path (Join-Path $codeSitePath 'dist'), $classicSitePath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeSitePath 'powerpages.config.json') -Value '{"siteName":"code-portal","compiledPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $codeSitePath 'dist/index.html') -Value 'candidate-code-content'
        Set-Content -LiteralPath (Join-Path $classicSitePath 'index.html') -Value 'candidate-classic-content'
        New-Item -ItemType Directory -Path (Join-Path $classicSitePath '.portalconfig') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $classicSitePath '.portalconfig/manifest.yml') -Value 'sensitive-deletion-details'
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                'solutioncomponent' { return @() }
                'powerpagesite' { return [pscustomobject]@{ powerpagesiteid = '11111111-1111-1111-1111-111111111111'; name = 'code-portal' } }
                'adx_website' { return [pscustomobject]@{ adx_websiteid = '22222222-2222-2222-2222-222222222222'; adx_name = 'classic-portal' } }
                default { throw "Unexpected read query: $TableName" }
            }
        }
        $savedPath = [Environment]::GetEnvironmentVariable('PATH', 'Process')
        $emptyPath = Join-Path $TestDrive 'empty-path'
        New-Item -ItemType Directory -Path $emptyPath -Force | Out-Null
        try {
            [Environment]::SetEnvironmentVariable('PATH', $emptyPath, 'Process')
            & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath
        }
        finally {
            [Environment]::SetEnvironmentVariable('PATH', $savedPath, 'Process')
        }

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $report.DeploymentImpact.Sites.Status | Should -Be 'PartiallyAssessed'
        @($report.DeploymentImpact.Sites.Operations | Where-Object Operation -eq 'Unassessed').Count | Should -Be 3
        $report.DeploymentImpact.Sites.Operations.Name | Should -Contain 'code-portal'
        $report.DeploymentImpact.Sites.Operations.Name | Should -Contain 'classic-portal'
        $report.DeploymentImpact.Sites.Operations.Path | Should -Contain '.portalconfig/manifest.yml'
        $reportText | Should -Not -Match '11111111-1111-1111-1111-111111111111|22222222-2222-2222-2222-222222222222|candidate-code-content|candidate-classic-content|sensitive-deletion-details'
    }

    It 'clears a handled PAC site download failure exit code' {
        . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/shared.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/power-pages.ps1')
        $config = @{ solutions = @(@{ name = 'Example'; codeSites = @('sites/code') }) }
        $codeSitePath = Join-Path $TestDrive 'sites/code'
        New-Item -ItemType Directory -Path (Join-Path $codeSitePath 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeSitePath 'powerpages.config.json') -Value '{"siteName":"code-portal","compiledPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $codeSitePath 'dist/index.html') -Value 'candidate-code-content'
        Mock Get-DataverseRecord { [pscustomobject]@{ powerpagesiteid = 'site-id'; name = 'code-portal' } }
        Mock Invoke-PacPagesCommand {
            $global:LASTEXITCODE = 17
            throw 'PAC download failed'
        }
        $global:LASTEXITCODE = 0

        $impact = Get-AnalysisConfiguredSiteImpact `
            -Config $config `
            -ArtifactsPath $TestDrive `
            -Connection ([pscustomobject]@{ Id = 'read-only-test-connection' }) `
            -EnvironmentName TEST `
            -TemporaryDirectory (Join-Path $TestDrive 'temporary')

        $impact.Status | Should -Be 'PartiallyAssessed'
        $impact.Operations.Operation | Should -Be 'Unassessed'
        $global:LASTEXITCODE | Should -Be 0
        Should -Invoke Invoke-PacPagesCommand -Times 1 -Exactly
    }

    It 'marks classic Power Pages deployment profiles unassessed while still comparing site files' {
        . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/shared.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/solutions.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/power-pages.ps1')
        $config = @{
            classicPowerPagesSites = @(
                @{ name = 'profiled-site'; path = 'sites/profiled'; websiteId = '12345678-1234-1234-1234-123456789012'; deploymentProfiles = @{ TEST = 'test'; OTHER = 'other' } }
                @{ name = 'missing-profile-site'; path = 'sites/missing-profile'; websiteId = '12345678-1234-1234-1234-123456789013'; deploymentProfiles = @{ TEST = 'missing' } }
            )
        }
        $profiledSitePath = Join-Path $script:candidatePath 'sites/profiled'
        $missingProfileSitePath = Join-Path $script:candidatePath 'sites/missing-profile'
        New-Item -ItemType Directory -Path (Join-Path $profiledSitePath 'deployment-profiles'), $missingProfileSitePath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $profiledSitePath 'index.html') -Value 'candidate-profiled-site'
        Set-Content -LiteralPath (Join-Path $profiledSitePath 'deployment-profiles/test.deployment.yml') -Value 'test-profile'
        Set-Content -LiteralPath (Join-Path $missingProfileSitePath 'index.html') -Value 'candidate-missing-profile-site'
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                'solutioncomponent' { return @() }
                'adx_website' {
                    return @(
                        [pscustomobject]@{ adx_websiteid = '22222222-2222-2222-2222-222222222222'; adx_name = 'profiled-site' }
                        [pscustomobject]@{ adx_websiteid = '33333333-3333-3333-3333-333333333333'; adx_name = 'missing-profile-site' }
                    )
                }
                default { throw "Unexpected read query: $TableName" }
            }
        }
        Set-Item -Path 'Function:Export-ClassicPowerPagesSite' -Value {
            param($Site, $EnvironmentUrl)
            $null = $EnvironmentUrl
            New-Item -ItemType Directory -Path $Site.Path -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $Site.Path 'index.html') -Value 'running-site'
        }

        $impact = Get-AnalysisConfiguredSiteImpact `
            -Config $config `
            -ArtifactsPath $script:candidatePath `
            -Connection ([pscustomobject]@{ Id = 'read-only-test-connection' }) `
            -EnvironmentName TEST `
            -TemporaryDirectory (Join-Path $TestDrive 'classic-site-comparison')

        $impact.Status | Should -Be 'PartiallyAssessed'
        $impact.Operations.Path | Should -Contain 'deployment-profiles/test.deployment.yml'
        $impact.Operations.Path | Should -Contain 'deployment-profiles'
        @($impact.Operations | Where-Object Operation -eq 'Update').Count | Should -Be 2
        @($impact.UnsupportedItems | Where-Object { $_.Type -eq 'ClassicPowerPagesSite' }).Count | Should -Be 2
    }

    It 'does not report target-only classic Power Pages files as confirmed deletions' {
        . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/shared.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/solutions.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/power-pages.ps1')
        $config = @{
            classicPowerPagesSites = @(
                @{ name = 'classic-portal'; path = 'sites/classic'; websiteId = '12345678-1234-1234-1234-123456789012' }
            )
        }
        $candidateSitePath = Join-Path $script:candidatePath 'sites/classic'
        New-Item -ItemType Directory -Path $candidateSitePath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $candidateSitePath 'index.html') -Value 'candidate-content'
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'adx_website' { return [pscustomobject]@{ adx_websiteid = '22222222-2222-2222-2222-222222222222'; adx_name = 'classic-portal' } }
                default { throw "Unexpected read query: $TableName" }
            }
        }
        Set-Item -Path 'Function:Export-ClassicPowerPagesSite' -Value {
            param($Site, $EnvironmentUrl)
            $null = $EnvironmentUrl
            New-Item -ItemType Directory -Path $Site.Path -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $Site.Path 'index.html') -Value 'running-content'
            Set-Content -LiteralPath (Join-Path $Site.Path 'target-only.html') -Value 'target-only-content'
        }

        $impact = Get-AnalysisConfiguredSiteImpact `
            -Config $config `
            -ArtifactsPath $script:candidatePath `
            -Connection ([pscustomobject]@{ Id = 'read-only-test-connection' }) `
            -EnvironmentName TEST `
            -TemporaryDirectory (Join-Path $TestDrive 'classic-site-deletion-comparison')

        $impact.Status | Should -Be 'PartiallyAssessed'
        @($impact.Operations | Where-Object Operation -eq 'Delete').Count | Should -Be 0
        ($impact.Operations | Where-Object Path -eq 'target-only.html').Operation | Should -Be 'Unassessed'
        $impact.UnsupportedItems.Type | Should -Contain 'ClassicPowerPagesSite'
    }

    It 'records an unavailable enhanced Power Pages site-table read as unassessed' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    classicPowerPagesSites = @(@{ name = 'classic-portal'; path = 'sites/classic'; websiteId = '12345678-1234-1234-1234-123456789012'; modelVersion = 2 })
}
'@
        $classicSitePath = Join-Path $script:candidatePath 'sites/classic'
        New-Item -ItemType Directory -Path $classicSitePath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $classicSitePath 'index.html') -Value 'candidate-classic-content'
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                'solutioncomponent' { return @() }
                'powerpagesite' { throw 'Enhanced Power Pages table is unavailable.' }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.Sites.Status | Should -Be 'PartiallyAssessed'
        $report.DeploymentImpact.Sites.Operations.Operation | Should -Be 'Unassessed'
        $report.DeploymentImpact.Sites.Operations.Name | Should -Be 'classic-portal'
        Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'powerpagesite' -and $Columns -contains 'powerpagesitetype'
        }
    }

    It 'marks configured sites partially assessed when their files cannot be inspected' {
        Set-Content -LiteralPath (Join-Path $script:candidatePath 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; codeSites = @('sites/missing') }) }"
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Example'; version = '1.0.1.0'; ismanaged = $false } }
                'solutioncomponent' { return @() }
                default { throw "Unexpected read query: $TableName" }
            }
        }

        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.Sites.Status | Should -Be 'PartiallyAssessed'
        @($report.DeploymentImpact.Sites.Operations).Count | Should -Be 0
        $report.UnsupportedConfiguredComponents.Type | Should -Contain 'CodeSite'
    }

    It 'reports an uninstalled solution and does not export or inspect layers' {
        Mock Get-DataverseRecord { return @() }

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.Solutions[0].Installed | Should -BeFalse
        $report.Solutions[0].ConfirmedFindings.Kind | Should -Contain 'SolutionNotInstalled'
        Should -Invoke Export-DataverseSolution -Times 0 -Exactly
        # One lookup for solution comparison plus one each for the Remove and Delete cleanup preview plans.
        Should -Invoke Get-DataverseRecord -Times 3 -Exactly -ParameterFilter { $TableName -eq 'solution' }
    }

    It 'lists root component types without identity and excludes them from identity findings' {
        New-AnalysisTestArtifact `
            -Path $script:candidatePath `
            -Version '1.1.0.0' `
            -Components @('example_flow', '') `
            -Content 'candidate with missing root identity'

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.Solutions[0].PossibleRisks.Kind | Should -Not -Contain 'ComponentAddedInCandidate'
        $unsupported = $report.Solutions[0].UnsupportedComponentTypes | Where-Object { $_.TypeId -eq '29' }
        $unsupported.Sources | Should -Contain 'Candidate'
        $unsupported.Status | Should -Be 'NotComparedByIdentity'
        $report.ComponentMappings.TargetComparisonStatus | Should -Contain 'MissingManifestIdentity'
    }

    It 'propagates export errors instead of producing a success-shaped report' {
        Mock Export-DataverseSolution { throw 'Read-only export denied.' }

        { & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath } |
            Should -Throw '*Read-only export denied*'
        Test-Path -LiteralPath $script:reportPath | Should -BeFalse
    }

    It 'rejects a missing baseline configuration before querying Dataverse' {
        Remove-Item -LiteralPath (Join-Path $script:baselinePath 'alm-config.psd1')

        { & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath } |
            Should -Throw '*BUILD artifact configuration was not found*'
        Should -Invoke Get-DataverseRecord -Times 0 -Exactly
    }

    It 'fails when no default connection is available' {
        Mock Get-DataverseConnection { return $null }

        { & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath } |
            Should -Throw '*No default Dataverse connection is available*'
        Should -Invoke Get-DataverseRecord -Times 0 -Exactly
    }

    It 'reports candidate package dependencies without printing component IDs' {
        New-AnalysisTestArtifact `
            -Path $script:candidatePath `
            -Version '1.1.0.0' `
            -Components @('example_flow') `
            -MissingDependencies @('<MissingDependency type="29" schemaName="required_flow" id="placeholder" parent="example_flow" />')

        & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $reportText = Get-Content -LiteralPath $script:reportPath -Raw
        $report = $reportText | ConvertFrom-Json
        $report.Solutions[0].PossibleRisks.Kind | Should -Contain 'MissingDependencyInCandidate'
        $reportText | Should -Not -Match 'placeholder'
    }

    It 'requires the target connection URL and rejects a conflicting environment label' {
        $env:DATAVERSE_URL = ''
        { & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath } |
            Should -Throw '*DATAVERSE_URL is not set*'
        $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
        $env:ALM_ENVIRONMENT_NAME = 'PROD'
        { & $script:analysisScript -BaselineArtifactsPath $script:baselinePath -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath } |
            Should -Throw '*does not match ALM_ENVIRONMENT_NAME*'
        Should -Invoke Get-DataverseConnection -Times 0 -Exactly
    }

    It 'runs environment analysis without Dataverse when requiresDataverse is false' {
        $offlineCandidate = Join-Path $TestDrive 'offline-candidate'
        New-Item -ItemType Directory -Path $offlineCandidate -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $offlineCandidate 'alm-config.psd1') -Value @'
@{
    requiresDataverse = $false
    cmrApps = @(
        @{
            key = 'contacts'
            sourceNamePattern = '^Contacts$'
            deploymentMode = 'artifact'
            roleAssignments = @(
                @{ role = 'MicrosoftAppReader'; principals = @('alice@example.com') }
            )
        }
    )
}
'@
        $env:DATAVERSE_URL = ''
        & $script:analysisScript -CandidateArtifactsPath $offlineCandidate -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.DeploymentImpact.Status | Should -Be 'PartiallyAssessed'
        $report.Drift.Status | Should -Be 'NotAssessed'
        @($report.UnsupportedConfiguredComponents | Where-Object Type -eq 'CmrApp').Count | Should -Be 1
        (Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw) | Should -Match 'PREVIEW: Environment comparison'
        Should -Invoke Get-DataverseConnection -Times 0 -Exactly
    }

    It 'reports when no deployment baseline is configured while still comparing the candidate' {
        & $script:analysisScript -CandidateArtifactsPath $script:candidatePath -EnvironmentName TEST -ReportPath $script:reportPath

        $report = Get-Content -LiteralPath $script:reportPath -Raw | ConvertFrom-Json
        $report.Solutions[0].PossibleRisks.Kind | Should -Contain 'NoBaselinePackage'
        $report.Solutions[0].PossibleRisks.Kind | Should -Contain 'ComponentAddedByCandidate'
        $report.Solutions[0].BaselineVersion | Should -Be ''
        $report.Builds.Baseline.State | Should -Be 'NoDeploymentRecorded'
        $report.Drift.Status | Should -Be 'NotAssessed'
        $report.DeploymentImpact.Status | Should -Be 'PartiallyAssessed'
        $summary = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:reportPath, '.md')) -Raw
        $summary | Should -Match '\*\*Not assessed\*\* - no last deployed build is recorded'
        $summary | Should -Match 'Possible effects of deploying the proposed build'
    }
}

Describe 'Environment analysis report sections' {
    BeforeAll {
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/common.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/configured-items-impact.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/runtime-value-impact.ps1')
    }

    It 'omits the configured-item section when there are no unassessed items' {
        $lines = [System.Collections.Generic.List[string]]::new()
        $report = [pscustomobject]@{ UnsupportedConfiguredComponents = @() }

        $output = @(Add-AnalysisConfiguredItemsReportSection -Lines $lines -Report $report)

        $output.Count | Should -Be 0
        $lines.Count | Should -Be 0
    }

    It 'preserves the configured-item section when an item is unassessed' {
        $lines = [System.Collections.Generic.List[string]]::new()
        $report = [pscustomobject]@{
            UnsupportedConfiguredComponents = @(
                [pscustomobject]@{
                    Type = 'DeploymentHook'
                    ConfigPath = 'hooks.preDeploy[0]'
                    Name = 'hooks/pre.ps1'
                    Reason = 'Hooks are not run during analysis.'
                }
            )
        }

        Add-AnalysisConfiguredItemsReportSection -Lines $lines -Report $report

        ($lines -join "`n") | Should -Match '## Other configured items'
        ($lines -join "`n") | Should -Match '\| Deployment hook \| hooks.preDeploy\[0\] \| hooks/pre.ps1 \| Hooks are not run during analysis\. \|'
    }

    It 'distinguishes no configured runtime values from matching values' {
        $lines = [System.Collections.Generic.List[string]]::new()
        $report = [pscustomobject]@{
            DeploymentImpact = [pscustomobject]@{
                RuntimeValues = [pscustomobject]@{ Status = 'NotConfigured'; Operations = @() }
            }
        }
        Add-AnalysisRuntimeValueReportSection -Lines $lines -Report $report
        ($lines -join "`n") | Should -Match 'No environment variable or connection reference values were provided'

        $lines.Clear()
        $report.DeploymentImpact.RuntimeValues.Status = 'Assessed'
        Add-AnalysisRuntimeValueReportSection -Lines $lines -Report $report
        ($lines -join "`n") | Should -Match 'No differences were found for the supplied environment variable and connection reference values'
        ($lines -join "`n") | Should -Not -Match 'No environment variable or connection reference values were provided'

        $lines.Clear()
        $report.DeploymentImpact.RuntimeValues.Status = 'PartiallyAssessed'
        $report.DeploymentImpact.RuntimeValues.Operations = @(
            [pscustomobject]@{ Type = 'EnvironmentVariable'; Name = 'contoso_missing'; Operation = 'Unassessed'; Reason = '' }
            [pscustomobject]@{ Type = 'ConnectionReference'; Name = 'contoso_connection'; Operation = 'Update'; Reason = 'The connection differs.' }
        )
        Add-AnalysisRuntimeValueReportSection -Lines $lines -Report $report
        $summary = $lines -join "`n"
        $summary | Should -Match '\| Environment variable \| Not assessed \| contoso_missing \| - \|'
        $summary | Should -Match '\| Connection reference \| Update \| contoso_connection \| The connection differs\. \|'
    }
}


Describe 'Environment analysis deployment surface inventory' {
    BeforeAll {
        . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/configured-items.ps1')
    }

    It 'reports configured Package Deployer deployment as an unassessed item' {
        $items = @(Get-AnalysisUnsupportedConfiguredComponent -Config @{ usePackageDeployer = $true })
        $item = @($items | Where-Object Type -eq 'PackageDeployerDeployment')
        $item.Count | Should -Be 1
        $item[0].Status | Should -Be 'NotCompared'
        $item[0].Reason | Should -Match 'does not simulate Package Deployer lifecycle'
    }

    It 'lists uncompared module parameters and data since the last deployment' {
        $config = @{
            solutions = @(@{ name = 'Example' })
            modules = @(@{ name = 'shared-network'; type = 'bicep'; source = 'infra/network' })
            data = @(@{ tableName = 'contoso_setting'; path = 'data/settings'; matchOn = @('contoso_name') })
        }

        $items = @(Get-AnalysisUnsupportedConfiguredComponent -Config $config)
        $types = @($items.Type)

        $types | Should -Contain 'InfrastructureParameter'
        $types | Should -Contain 'DataBaseline'
        ($items | Where-Object Type -eq 'InfrastructureParameter').Name | Should -Be 'shared-network'
        ($items | Where-Object Type -eq 'DataBaseline').Reason | Should -Match 'not with the last deployed build'
    }

    It 'marks configured deployment dependencies and dependency stages as not compared' {
        $config = @{
            solutions = @(@{ name = 'Example'; codeSites = @(@{ path = 'sites/portal'; dependsOn = @('phase:publish') }) })
            data = @(@{ tableName = 'contoso_setting'; dependsOn = @('phase:postImport') })
            hooks = @{ afterPublish = @(@{ name = 'seed'; script = 'hooks/seed.ps1'; dependsOn = @('data:contoso_setting') }) }
        }

        $items = @(Get-AnalysisUnsupportedConfiguredComponent -Config $config)
        $order = @($items | Where-Object Type -eq 'DeploymentOrder')
        $order.Count | Should -Be 1
        $order[0].Status | Should -Be 'NotCompared'
        $order[0].Reason | Should -Match 'does not simulate phase placement'
        @($items | Where-Object { $_.Type -eq 'DeploymentHook' -and $_.ConfigPath -eq 'hooks.afterPublish[0]' }).Count | Should -Be 1
        $reordered = @{
            hooks = @{
                postDeploy = @(
                    @{ name = 'late'; script = 'hooks/late.ps1'; dependsOn = @('first') }
                    @{ name = 'first'; script = 'hooks/first.ps1'; dependsOn = @() }
                )
            }
        }
        $reorderedItems = @(Get-AnalysisUnsupportedConfiguredComponent -Config $reordered)
        ($reorderedItems | Where-Object ConfigPath -eq 'hooks.postDeploy[0]').Name | Should -Be 'hooks/late.ps1'
        ($reorderedItems | Where-Object ConfigPath -eq 'hooks.postDeploy[1]').Name | Should -Be 'hooks/first.ps1'

        $defaultItems = @(Get-AnalysisUnsupportedConfiguredComponent -Config @{
                data = @(@{ tableName = 'plain'; path = 'data/plain' })
                hooks = @{ postDeploy = @('hooks/plain.ps1') }
            })
        @($defaultItems | Where-Object Type -eq 'DeploymentOrder').Count | Should -Be 0
    }
}


Describe 'Environment analysis hook and code app helpers' {
    BeforeAll {
        . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/shared.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/solutions.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/code-apps.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/deployment-hooks.ps1')

        function ConvertTo-TestEntryHashMap {
            param([hashtable]$Values)
            $hashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($key in $Values.Keys) { $hashes.Add([string]$key, [string]$Values[$key]) }
            return $hashes
        }

        function ConvertTo-TestCodeAppSnapshot {
            param([hashtable]$Values)
            [pscustomobject]@{ EntryHashes = ConvertTo-TestEntryHashMap -Values $Values }
        }
    }

    It 'reports each Code App configuration state without comparing unrelated solutions' {
        $notConfigured = Get-AnalysisCodeAppPackageImpact -Config @{ solutions = @(@{ name = 'Other'; codeApps = @('apps/client') }) } -SolutionName 'Example'
        $notConfigured.Status | Should -Be 'NotConfigured'

        $empty = Get-AnalysisCodeAppPackageImpact -Config @{ solutions = @(@{ name = 'Example'; codeApps = @() }) } -SolutionName 'Example'
        $empty.Status | Should -Be 'NotConfigured'

        $missingPackage = Get-AnalysisCodeAppPackageImpact -Config @{ solutions = @(@{ name = 'Example'; codeApps = @('apps/client') }) } -SolutionName 'Example'
        $missingPackage.Status | Should -Be 'NotAssessed'
        $missingPackage.UnsupportedItems[0].Reason | Should -Match 'package is unavailable'

        $pac = Get-AnalysisCodeAppPackageImpact -Config @{ solutions = @(@{ name = 'Example'; codeApps = @('apps/client'); codeAppPublishMethod = 'pac' }) } -SolutionName 'Example' -CandidateSnapshot (ConvertTo-TestCodeAppSnapshot -Values @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'candidate' })
        $pac.Status | Should -Be 'NotAssessed'
        $pac.UnsupportedItems[0].Reason | Should -Match 'PAC Code App publishing'

        $noFiles = Get-AnalysisCodeAppPackageImpact -Config @{ solutions = @(@{ name = 'Example'; codeApps = @('apps/client') }) } -SolutionName 'Example' -CandidateSnapshot (ConvertTo-TestCodeAppSnapshot -Values @{ 'other/file.js' = 'candidate' })
        $noFiles.Status | Should -Be 'NotAssessed'
        $noFiles.UnsupportedItems[0].Reason | Should -Match 'contains no Code App files'

        $noExpected = Get-AnalysisCodeAppPackageImpact -Config @{ solutions = @(@{ name = 'Example'; codeApps = @('apps/client') }) } -SolutionName 'Example' -CandidateSnapshot (ConvertTo-TestCodeAppSnapshot -Values @{ 'CanvasApps/example_CodeAppPackages/app.js' = 'candidate' })
        $noExpected.Status | Should -Be 'NotAssessed'
        $noExpected.UnsupportedItems[0].Reason | Should -Match 'No package from the current environment'
    }

    It 'reports Code App file changes against baseline or live packages' {
        $config = @{ solutions = @(@{ name = 'Example'; codeApps = @('apps/client') }) }
        $baseline = ConvertTo-TestCodeAppSnapshot -Values @{
            'CanvasApps/example_CodeAppPackages/removed.js' = 'removed'
            'CanvasApps/example_CodeAppPackages/app.js' = 'baseline'
        }
        $candidate = ConvertTo-TestCodeAppSnapshot -Values @{
            'CanvasApps/example_CodeAppPackages/added.js' = 'added'
            'CanvasApps/example_CodeAppPackages/app.js' = 'candidate'
        }

        $againstBaseline = Get-AnalysisCodeAppPackageImpact -Config $config -SolutionName 'Example' -BaselineSnapshot $baseline -CandidateSnapshot $candidate
        $againstBaseline.Status | Should -Be 'PartiallyAssessed'
        @($againstBaseline.Operations.Operation) | Should -Contain 'Create'
        @($againstBaseline.Operations.Operation) | Should -Contain 'Update'
        @($againstBaseline.Operations.Operation) | Should -Contain 'Delete'
        $againstBaseline.Operations[0].ComparisonBasis | Should -Be 'Last deployed BUILD package'
        $againstBaseline.UnsupportedItems[0].Reason | Should -Match 'current environment Code App package cannot be read'

        $live = ConvertTo-TestCodeAppSnapshot -Values @{
            'CanvasApps/example_CodeAppPackages/app.js' = 'baseline'
        }
        $againstLive = Get-AnalysisCodeAppPackageImpact -Config $config -SolutionName 'Example' -BaselineSnapshot $baseline -CandidateSnapshot $candidate -LiveSnapshot $live -LivePackageAvailable
        $againstLive.Status | Should -Be 'Assessed'
        $againstLive.UnsupportedItems | Should -BeNullOrEmpty
        $againstLive.Operations[0].ComparisonBasis | Should -Be 'Live target package'
    }

    It 'keeps original configured indices when hook dependencies reorder entries' {
        $config = @{
            hooks = @{
                postDeploy = @(
                    @{ name = 'late'; script = 'hooks/late.ps1'; dependsOn = @('first') }
                    @{ name = 'first'; script = 'hooks/first.ps1'; dependsOn = @() }
                )
            }
        }
        $hooks = @(Get-AnalysisConfiguredHookPath -Config $config)
        ($hooks | Where-Object Path -eq 'hooks/late.ps1').ConfigIndex | Should -Be 0
        ($hooks | Where-Object Path -eq 'hooks/first.ps1').ConfigIndex | Should -Be 1
    }

    It 'resolves configured hook paths and artifact files defensively' {
        @(Get-AnalysisConfiguredHookPath -Config $null) | Should -BeNullOrEmpty
        @(Get-AnalysisConfiguredHookPath -Config @{}) | Should -BeNullOrEmpty
        @(Get-AnalysisConfiguredHookPath -Config @{ hooks = @('not-a-map') }) | Should -BeNullOrEmpty
        $hooks = @(Get-AnalysisConfiguredHookPath -Config @{
                hooks = @{
                    preDeploy      = @('hooks/pre.ps1', '', ' hooks\other.ps1 ')
                    dataMigrations = @()
                    postDeploy     = @('hooks/post.ps1')
                }
            })
        $hooks.Count | Should -Be 3
        $hooks[0].Path | Should -Be 'hooks/pre.ps1'
        $hooks[1].Path | Should -Be 'hooks/other.ps1'
        $hooks[2].HookType | Should -Be 'postDeploy'

        $root = Join-Path $TestDrive 'artifact'
        New-Item -ItemType Directory -Path (Join-Path $root 'hooks') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'hooks/app.ps1') -Value 'Write-Output test'
        Get-AnalysisArtifactHookFile -ArtifactsPath $root -HookPath 'hooks/app.ps1' | Should -Be (Join-Path $root 'hooks/app.ps1')
        Get-AnalysisArtifactHookFile -ArtifactsPath $root -HookPath '../outside.ps1' | Should -BeNullOrEmpty
        Get-AnalysisArtifactHookFile -ArtifactsPath $root -HookPath 'hooks/missing.ps1' | Should -BeNullOrEmpty
        Get-AnalysisFileHash -Path (Join-Path $root 'hooks/app.ps1') | Should -Match '^[0-9A-F]+$'
    }

    It 'compares hook files and keeps their effects unassessed' {
        $none = Get-AnalysisDeploymentHookImpact -CandidateArtifactsPath $TestDrive -CandidateConfig @{}
        $none.Status | Should -Be 'NotConfigured'

        $candidateOnly = Get-AnalysisDeploymentHookImpact -CandidateArtifactsPath $TestDrive -CandidateConfig @{ hooks = @{ postDeploy = @('hooks/post.ps1') } }
        $candidateOnly.Status | Should -Be 'NotAssessed'
        $candidateOnly.Reason | Should -Match 'No last deployed build'

        $baselineRoot = Join-Path $TestDrive 'baseline-hooks'
        $candidateRoot = Join-Path $TestDrive 'candidate-hooks'
        New-Item -ItemType Directory -Path (Join-Path $baselineRoot 'hooks') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $candidateRoot 'hooks') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $baselineRoot 'hooks/changed.ps1') -Value 'baseline'
        Set-Content -LiteralPath (Join-Path $candidateRoot 'hooks/changed.ps1') -Value 'candidate'
        Set-Content -LiteralPath (Join-Path $baselineRoot 'hooks/same.ps1') -Value 'same'
        Set-Content -LiteralPath (Join-Path $candidateRoot 'hooks/same.ps1') -Value 'same'
        Set-Content -LiteralPath (Join-Path $baselineRoot 'hooks/removed.ps1') -Value 'removed'
        Set-Content -LiteralPath (Join-Path $candidateRoot 'hooks/added.ps1') -Value 'added'
        Set-Content -LiteralPath (Join-Path $candidateRoot 'hooks/outside.ps1') -Value 'outside'
        $config = @{
            hooks = @{
                preDeploy  = @('hooks/changed.ps1', 'hooks/same.ps1', '[alm]/hooks/shared.ps1', 'hooks/missing.ps1')
                postDeploy = @('hooks/added.ps1', '[alm]/hooks/outside.ps1')
            }
        }
        $baselineConfig = @{
            hooks = @{
                preDeploy = @('hooks/changed.ps1', 'hooks/same.ps1', 'hooks/removed.ps1', 'hooks/missing.ps1', '[alm]/hooks/shared.ps1')
            }
        }

        $impact = Get-AnalysisDeploymentHookImpact `
            -BaselineArtifactsPath $baselineRoot `
            -CandidateArtifactsPath $candidateRoot `
            -BaselineConfig $baselineConfig `
            -CandidateConfig $config
        $impact.Status | Should -Be 'PartiallyAssessed'
        @($impact.Operations.Change) | Should -Contain 'Changed'
        @($impact.Operations.Change) | Should -Contain 'Added'
        @($impact.Operations.Change) | Should -Contain 'Removed'
        @($impact.Operations.Change) | Should -Contain 'Unassessed'
        @($impact.Operations.Path) | Should -Not -Contain 'hooks/same.ps1'
        @($impact.Operations | Where-Object Path -eq '[alm]/hooks/shared.ps1').Reason | Should -Match '\[alm\] placeholder'
        @($impact.Operations | Where-Object Path -eq '[alm]/hooks/outside.ps1').Change | Should -Be 'Unassessed'
    }
}

Describe 'Environment analysis report label helpers' {
    BeforeAll {
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/common.ps1')
        . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/deployment-hook-impact.ps1')
    }

    It 'renders status, source and item labels' {
        Get-AnalysisReportStatusLabel -Status 'Assessed' | Should -Be 'Assessed'
        Get-AnalysisReportStatusLabel -Status 'PartiallyAssessed' | Should -Be 'Partially assessed'
        Get-AnalysisReportStatusLabel -Status 'NotAssessed' | Should -Be 'Not assessed'
        Get-AnalysisReportStatusLabel -Status 'NotConfigured' | Should -Be 'Not configured'
        Get-AnalysisReportStatusLabel -Status 'NotComparedByIdentity' | Should -Be 'Not compared'
        Get-AnalysisReportStatusLabel -Status 'NotEvaluated' | Should -Be 'Not checked'
        Get-AnalysisReportStatusLabel -Status 'CustomStatus' | Should -Be 'Custom Status'
        Get-AnalysisReportStatusLabel | Should -Be 'Unknown'
        Get-AnalysisReportSourceLabel -Source 'Baseline' | Should -Be 'Last deployed build'
        Get-AnalysisReportSourceLabel -Source 'Candidate' | Should -Be 'Proposed build'
        Get-AnalysisReportSourceLabel -Source 'Live' | Should -Be 'Current environment'
        Get-AnalysisReportSourceLabel -Source 'Other' | Should -Be 'Other'
        Get-AnalysisConfiguredItemTypeLabel -Type 'CmrApp' | Should -Be 'CMR app'
        Get-AnalysisConfiguredItemTypeLabel -Type 'ProcessOwnership' | Should -Be 'Process ownership and activation'
        Get-AnalysisConfiguredItemTypeLabel -Type 'ManagedIdentity' | Should -Be 'Managed identity'
        Get-AnalysisConfiguredItemTypeLabel -Type 'PublishCustomizations' | Should -Be 'Customization publishing'
        Get-AnalysisConfiguredItemTypeLabel -Type 'SolutionImportMode' | Should -Be 'Solution import behavior'
        Get-AnalysisConfiguredItemTypeLabel -Type 'InfrastructureParameter' | Should -Be 'Infrastructure parameter values'
        Get-AnalysisConfiguredItemTypeLabel -Type 'DataBaseline' | Should -Be 'Data drift since last deployment'
        Get-AnalysisConfiguredItemTypeLabel -Type 'CodeSite' | Should -Be 'Power Pages code site'
        Get-AnalysisConfiguredItemTypeLabel -Type 'UnknownThing' | Should -Be 'Unknown Thing'
        Get-AnalysisConfiguredItemTypeLabel | Should -Be 'Other'
    }

    It 'renders finding labels and descriptions' {
        $finding = [pscustomobject]@{ Kind = 'UnmanagedLayer'; LayerName = 'Active' }
        Get-AnalysisFindingLabel -Finding $finding | Should -Be 'Unmanaged customization'
        Get-AnalysisFindingDescription -Finding $finding | Should -Match 'Active'
        (Get-AnalysisFindingLabel -Finding ([pscustomobject]@{ Kind = 'CandidatePackageContentDiffersFromBaseline'; Files = @([pscustomobject]@{ Path = 'customizations.xml' }) })) | Should -Be 'Package files differ from last deployed build'
        (Get-AnalysisFindingDescription -Finding ([pscustomobject]@{ Kind = 'CandidatePackageContentDiffersFromBaseline'; Files = @([pscustomobject]@{ Path = 'customizations.xml' }) })) | Should -Match 'customizations.xml'
        (Get-AnalysisFindingDescription -Finding ([pscustomobject]@{ Kind = 'OtherKind'; Reason = 'Explicit reason' })) | Should -Be 'Explicit reason'
        (Get-AnalysisFindingDescription -Finding ([pscustomobject]@{ Kind = 'OtherKind' })) | Should -Be 'Other Kind'
        (Get-AnalysisComponentMatchLabel -Mapping ([pscustomobject]@{ IdentityStatus = 'MissingIdentity' })) | Should -Be 'No component ID or schema name to match'
        (Get-AnalysisComponentMatchLabel -Mapping ([pscustomobject]@{ MappingStatus = 'Mapped' })) | Should -Be 'Matched; Dataverse table identified'
        (Get-AnalysisComponentMatchLabel -Mapping ([pscustomobject]@{})) | Should -Be 'Matched by component type and ID or schema name'
        (Get-AnalysisTargetComparisonLabel -Mapping ([pscustomobject]@{ TargetComparisonStatus = 'Compared' })) | Should -Be 'Compared with the environment'
        (Get-AnalysisTargetComparisonLabel -Mapping ([pscustomobject]@{ TargetComparisonStatus = 'MissingManifestIdentity' })) | Should -Be 'Not compared: no component ID in the package'
        (Get-AnalysisTargetComparisonLabel -Mapping ([pscustomobject]@{ TargetComparisonStatus = 'SomethingElse' })) | Should -Be 'Something Else'
        ConvertTo-AnalysisMarkdownCell -Text "a & b < c > d | e`rj`nk" | Should -Be 'a &amp; b &lt; c &gt; d \| e j k'
    }

    It 'renders deployment hook states and operations' {
        $lines = [System.Collections.Generic.List[string]]::new()
        Add-AnalysisDeploymentHookReportSection -Lines $lines -Report ([pscustomobject]@{ DeploymentImpact = [pscustomobject]@{ Hooks = [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); Reason = '' } } })
        ($lines -join "`n") | Should -Match 'No deployment hooks are configured'

        $lines.Clear()
        Add-AnalysisDeploymentHookReportSection -Lines $lines -Report ([pscustomobject]@{ DeploymentImpact = [pscustomobject]@{ Hooks = [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); Reason = '' } } })
        ($lines -join "`n") | Should -Match 'No last deployed build is recorded, so hook file changes cannot be checked'

        $lines.Clear()
        Add-AnalysisDeploymentHookReportSection -Lines $lines -Report ([pscustomobject]@{ DeploymentImpact = [pscustomobject]@{ Hooks = [pscustomobject]@{ Status = 'PartiallyAssessed'; Operations = @(); Reason = '' } } })
        ($lines -join "`n") | Should -Match 'No configured deployment hook file changes were identified'

        $lines.Clear()
        Add-AnalysisDeploymentHookReportSection -Lines $lines -Report ([pscustomobject]@{
                DeploymentImpact = [pscustomobject]@{
                    Hooks = [pscustomobject]@{
                        Status = 'PartiallyAssessed'
                        Reason = ''
                        Operations = @(
                            [pscustomobject]@{ Change = 'Added'; HookType = 'preDeploy'; Path = 'hooks/a.ps1'; Reason = '' }
                            [pscustomobject]@{ Change = 'Changed'; HookType = 'dataMigrations'; Path = 'hooks/b.ps1'; Reason = 'Changed reason.' }
                            [pscustomobject]@{ Change = 'Removed'; HookType = 'postDeploy'; Path = 'hooks/c.ps1'; Reason = 'Removed reason.' }
                            [pscustomobject]@{ Change = 'Unassessed'; HookType = 'postDeploy'; Path = 'hooks/d.ps1'; Reason = 'Unknown reason.' }
                        )
                    }
                }
            })
        $summary = $lines -join "`n"
        $summary | Should -Match '\| Added \| preDeploy \| hooks/a\.ps1 \| Unknown \|'
        $summary | Should -Match '\| Changed \| dataMigrations \| hooks/b\.ps1 \| Changed reason\. \|'
        $summary | Should -Match '\| Removed \| postDeploy \| hooks/c\.ps1 \| Removed reason\. \|'
        $summary | Should -Match '\| Not assessed \| postDeploy \| hooks/d\.ps1 \| Unknown reason\. \|'
    }
}
