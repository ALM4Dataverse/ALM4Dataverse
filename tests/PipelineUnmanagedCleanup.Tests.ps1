BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/unmanaged-cleanup.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/unmanaged-cleanup-impact.ps1')

    function Get-DataverseSolutionFileComponent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [CmdletBinding()]
        param([string]$SolutionFile, [switch]$IncludeSubcomponents)
    }
    function Clear-DataverseMetadataCache {
        [CmdletBinding()]
        param()
    }
    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param(
            [string]$TableName,
            [System.Collections.IDictionary]$FilterValues,
            [string[]]$Columns,
            [int]$Top
        )
    }
    function Get-DataverseSolutionComponent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [CmdletBinding()]
        param([string]$SolutionName, [switch]$IncludeImpliedSubcomponents)
    }
    function Get-DataverseEntityMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding()]
        param([switch]$ExcludeAttributes, [switch]$ExcludeRelationships, [switch]$ExcludePrivileges, [string]$EntityName)
    }
    function Get-DataverseAttributeMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding()]
        param([string]$EntityName, [string]$AttributeName)
    }
    function Get-DataverseRelationshipMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding()]
        param([string]$EntityName, [string]$RelationshipName)
    }
    function Get-DataverseOptionSetMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding()]
        param([string]$EntityName, [string]$Name)
    }
    function Get-DataverseEntityKeyMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding()]
        param([string]$EntityName, [string]$KeyName)
    }
    function Get-DataverseComponentDependency {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [CmdletBinding()]
        param([guid]$ObjectId, [int]$ComponentType, [switch]$RequiredBy, [switch]$Dependent)
    }
    function Remove-DataverseSolutionComponent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$SolutionName, [guid]$ComponentId, [int]$ComponentType, [switch]$IfExists)
    }
    function Remove-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$TableName, [guid]$Id, [switch]$IfExists)
    }
    function Remove-DataverseEntityMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$EntityName)
    }
    function Remove-DataverseAttributeMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$EntityName, [string]$AttributeName)
    }
    function Remove-DataverseRelationshipMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$SchemaName)
    }
    function Remove-DataverseOptionSetMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$Name, [switch]$IfExists)
    }
    function Remove-DataverseEntityKeyMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these parameters.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse cmdlet name.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$EntityName, [string]$KeyName)
    }

    function New-AlmCleanupSolutionFile {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixture creates a temporary solution archive only.')]
        param(
            [string]$Path,
            [string]$UniqueName = 'Example',
            [object[]]$RootComponents = @()
        )
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $rootXml = foreach ($root in $RootComponents) {
            $attributes = @("type=`"$($root['Type'])`"")
            if ($root.ContainsKey('Id') -and $root['Id']) { $attributes += "id=`"$($root['Id'])`"" }
            if ($root.ContainsKey('Name') -and $root['Name']) { $attributes += "schemaName=`"$($root['Name'])`"" }
            if ($root.ContainsKey('Behavior') -and $null -ne $root['Behavior']) { $attributes += "behavior=`"$($root['Behavior'])`"" }
            "<RootComponent $($attributes -join ' ') />"
        }
        $solutionXml = "<ImportExportXml><SolutionManifest><UniqueName>$UniqueName</UniqueName><RootComponents>$($rootXml -join '')</RootComponents></SolutionManifest></ImportExportXml>"
        $customizationsXml = '<ImportExportXml><Entities /></ImportExportXml>'
        if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew)
        try {
            $zip = [System.IO.Compression.ZipArchive]::new($stream, [System.IO.Compression.ZipArchiveMode]::Create)
            try {
                foreach ($entryName in @('solution.xml', 'customizations.xml')) {
                    $entry = $zip.CreateEntry($entryName)
                    $writer = [System.IO.StreamWriter]::new($entry.Open())
                    try {
                        $writer.Write($(if ($entryName -eq 'solution.xml') { $solutionXml } else { $customizationsXml }))
                    }
                    finally { $writer.Dispose() }
                }
            }
            finally { $zip.Dispose() }
        }
        finally { $stream.Dispose() }
    }
}

Describe 'Unmanaged cleanup mode' {
    It 'defaults to Remove and accepts Remove or Delete' {
        Get-AlmUnmanagedCleanupMode -SolutionConfig @{ name = 'Example' } | Should -Be 'Remove'
        Get-AlmUnmanagedCleanupMode -SolutionConfig @{ name = 'Example'; unmanagedCleanup = $null } | Should -Be 'Remove'
        Get-AlmUnmanagedCleanupMode -SolutionConfig @{ name = 'Example'; unmanagedCleanup = 'delete' } | Should -Be 'Delete'
        Get-AlmUnmanagedCleanupMode -SolutionConfig @{ name = 'Example'; unmanagedCleanup = 'Remove' } | Should -Be 'Remove'
        { Get-AlmUnmanagedCleanupMode -SolutionConfig @{ name = 'Example'; unmanagedCleanup = 'Report' } } | Should -Throw '*invalid*'
    }
}

Describe 'Unmanaged component cleanup' {
    BeforeEach {
        $script:solutionFile = Join-Path $TestDrive "Example-$([guid]::NewGuid().ToString('N')).zip"
        $script:solutionId = [guid]::NewGuid()
        $script:staleWorkflowId = [guid]::NewGuid()
        $script:staleAttributeId = [guid]::NewGuid()
        $script:tableId = [guid]::NewGuid()
        $script:rootComponentId = [guid]::NewGuid()
        $script:targetRows = @()
        $script:summaryRows = @()
        $script:definitionRows = @()
        $script:entityMetadata = @()
        $script:attributeMetadata = @()
        $script:candidateChildren = @()
        $script:recordExists = $false
        $script:otherSolutionMemberships = @()

        Mock Get-DataverseEntityMetadata { return $script:entityMetadata }
        Mock Get-DataverseAttributeMetadata { return $script:attributeMetadata }
        Mock Get-DataverseRelationshipMetadata { return @() }
        Mock Get-DataverseOptionSetMetadata { return @() }
        Mock Get-DataverseEntityKeyMetadata { return @() }
        Mock Get-DataverseComponentDependency { return @() }
        Mock Remove-DataverseSolutionComponent {}
        Mock Remove-DataverseRecord {}
        Mock Remove-DataverseEntityMetadata {}
        Mock Remove-DataverseAttributeMetadata {}
        Mock Remove-DataverseRelationshipMetadata {}
        Mock Remove-DataverseOptionSetMetadata {}
        Mock Remove-DataverseEntityKeyMetadata {}
        Mock Get-DataverseSolutionFileComponent { return $script:candidateChildren }
        Mock Get-DataverseSolutionComponent { return @() }

        Mock Get-DataverseRecord {
            if ($TableName -eq 'msdyn_solutioncomponentsummary') {
                return $script:summaryRows
            }
            switch ($TableName) {
                'solution' {
                    return [pscustomobject]@{ solutionid = $script:solutionId; uniquename = 'Example'; ismanaged = $false }
                }
                'solutioncomponent' {
                    if ($FilterValues.ContainsKey('objectid')) {
                        return @($script:targetRows + $script:otherSolutionMemberships)
                    }
                    return $script:targetRows
                }
                'solutioncomponentdefinition' { return $script:definitionRows }
                'msdyn_solutioncomponentcountsummary' { return @() }
                'msdyn_componentlayer' { return @() }
                default {
                    if ($script:recordExists -and $TableName -eq 'workflow') {
                        return @([pscustomobject]@{ workflowid = $script:staleWorkflowId })
                    }
                    return @()
                }
            }
        }
    }

    It 'removes a stale root component from the solution by default without deleting it' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid  = $script:rootComponentId
                solutionid           = $script:solutionId
                componenttype        = 29
                objectid             = $script:staleWorkflowId
                rootsolutioncomponentid = $null
                rootcomponentbehavior = 0
                ismetadata           = $false
            })
        $script:summaryRows = @([pscustomobject]@{
                msdyn_componenttype = 29; msdyn_objectid = $script:staleWorkflowId
                msdyn_name = 'contoso_flow'; msdyn_uniquename = 'contoso_flow'; msdyn_schemaname = 'contoso_flow'
            })

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification

        $plan.Mode | Should -Be 'Remove'
        $plan.Items.Count | Should -Be 1
        $plan.Items[0].Action | Should -Be 'Remove'
        $plan.Items[0].StaleReason | Should -Be 'NotInCandidateSolution'
        Should -Invoke Remove-DataverseSolutionComponent -Times 1 -Exactly -ParameterFilter {
            $SolutionName -eq 'Example' -and $ComponentId -eq $script:staleWorkflowId -and $ComponentType -eq 29
        }
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'does not consider candidate root components stale' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @(
            @{ Type = 29; Id = $script:staleWorkflowId.ToString('B'); Name = 'contoso_flow'; Behavior = 0 }
        )
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })

        $plan = Get-AlmUnmanagedCleanupPlan -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Remove

        $plan.Items.Count | Should -Be 0
    }

    It 'deletes a stale unshared record-backed component in Delete mode' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $script:definitionRows = @([pscustomobject]@{
                solutioncomponenttype = 29; name = 'Workflow'; primaryentityname = 'workflow'
                ismetadata = $false
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'workflow'; ObjectTypeCode = 4703
                PrimaryIdAttribute = 'workflowid'; PrimaryNameAttribute = 'name'
            })
        $script:recordExists = $true

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items.Count | Should -Be 1
        $plan.Items[0].MappingSource | Should -Be 'solutioncomponentdefinition'
        $plan.Items[0].DeletePrimitive.Kind | Should -Be 'Record'
        $plan.Items[0].Action | Should -Be 'Delete'
        Should -Invoke Remove-DataverseSolutionComponent -Times 1 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'workflow' -and $Id -eq $script:staleWorkflowId
        }
    }

    It 'only unlinks a stale component that belongs to another solution even in Delete mode' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $script:otherSolutionMemberships = @([pscustomobject]@{
                solutionid = [guid]::NewGuid(); componenttype = 29; objectid = $script:staleWorkflowId
            })
        $script:definitionRows = @([pscustomobject]@{
                solutioncomponenttype = 29; name = 'Workflow'; primaryentityname = 'workflow'; ismetadata = $false
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'workflow'; PrimaryIdAttribute = 'workflowid'; PrimaryNameAttribute = 'name'
            })
        $script:recordExists = $true

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items[0].Shared | Should -BeTrue
        $plan.Items[0].Action | Should -Be 'RemoveOnlyShared'
        Should -Invoke Remove-DataverseSolutionComponent -Times 1 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'deletes a removed attribute under a retained table using the attribute metadata primitive' {
        $rootRowId = [guid]::NewGuid().ToString('D')
        $childRowId = [guid]::NewGuid().ToString('D')
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @(
            @{ Type = 1; Name = 'contoso_widget'; Behavior = 0 }
        )
        $script:targetRows = @(
            [pscustomobject]@{
                solutioncomponentid = $rootRowId; solutionid = $script:solutionId
                componenttype = 1; objectid = $script:tableId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            }
            [pscustomobject]@{
                solutioncomponentid = $childRowId; solutionid = $script:solutionId
                componenttype = 2; objectid = $script:staleAttributeId
                rootsolutioncomponentid = $rootRowId; rootcomponentbehavior = 0; ismetadata = $true
            }
        )
        $script:summaryRows = @(
            [pscustomobject]@{
                msdyn_componenttype = 1; msdyn_objectid = $script:tableId
                msdyn_schemaname = 'contoso_widget'; msdyn_name = 'Widget'; msdyn_primaryentityname = 'contoso_widget'
            }
            [pscustomobject]@{
                msdyn_componenttype = 2; msdyn_objectid = $script:staleAttributeId
                msdyn_schemaname = 'contoso_removed'; msdyn_name = 'Removed'
                msdyn_primaryentityname = 'contoso_widget'; msdyn_primaryidattribute = 'contoso_widgetid'
            }
        )
        $script:definitionRows = @(
            [pscustomobject]@{ solutioncomponenttype = 1; name = 'Entity'; primaryentityname = 'contoso_widget'; ismetadata = $true }
            [pscustomobject]@{ solutioncomponenttype = 2; name = 'Attribute'; primaryentityname = 'contoso_widget'; ismetadata = $true }
        )
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'contoso_widget'; MetadataId = $script:tableId
                PrimaryIdAttribute = 'contoso_widgetid'; PrimaryNameAttribute = 'contoso_name'
            })
        $script:attributeMetadata = @([pscustomobject]@{
                MetadataId = $script:staleAttributeId; LogicalName = 'contoso_removed'
                IsCustomAttribute = $true; IsManaged = $false
            })

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items.Count | Should -Be 1
        $plan.Items[0].IsSubcomponent | Should -BeTrue
        $plan.Items[0].ComponentType | Should -Be 2
        $plan.Items[0].ParentTableName | Should -Be 'contoso_widget'
        $plan.Items[0].DeletePrimitive.Kind | Should -Be 'AttributeMetadata'
        $plan.Items[0].DeletePrimitive.AttributeName | Should -Be 'contoso_removed'
        $plan.Items[0].Action | Should -Be 'Delete'
        Should -Invoke Remove-DataverseSolutionComponent -Times 1 -Exactly -ParameterFilter {
            $ComponentId -eq $script:staleAttributeId -and $ComponentType -eq 2
        }
        Should -Invoke Remove-DataverseAttributeMetadata -Times 1 -Exactly -ParameterFilter {
            $EntityName -eq 'contoso_widget' -and $AttributeName -eq 'contoso_removed'
        }
    }

    It 'does not report a table child extracted from the candidate package as stale' {
        $rootRowId = [guid]::NewGuid().ToString('D')
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @(
            @{ Type = 1; Name = 'contoso_widget'; Behavior = 0 }
        )
        $script:targetRows = @(
            [pscustomobject]@{
                solutioncomponentid = $rootRowId; solutionid = $script:solutionId
                componenttype = 1; objectid = $script:tableId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            }
            [pscustomobject]@{
                solutioncomponentid = [guid]::NewGuid().ToString('D'); solutionid = $script:solutionId
                componenttype = 2; objectid = $script:staleAttributeId
                rootsolutioncomponentid = $rootRowId; rootcomponentbehavior = 0; ismetadata = $true
            }
        )
        $script:summaryRows = @(
            [pscustomobject]@{ msdyn_componenttype = 1; msdyn_objectid = $script:tableId; msdyn_schemaname = 'contoso_widget' }
            [pscustomobject]@{ msdyn_componenttype = 2; msdyn_objectid = $script:staleAttributeId; msdyn_schemaname = 'contoso_kept' }
        )
        $script:candidateChildren = @([pscustomobject]@{
                ObjectId = 'contoso_kept'; ComponentType = 2; IsSubcomponent = $true
                ParentComponentType = 1; ParentTableName = 'contoso_widget'
            })

        $plan = Get-AlmUnmanagedCleanupPlan -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Remove

        $plan.Items.Count | Should -Be 0
    }

    It 'reports an unassessable table child type instead of treating it as stale' {
        $rootRowId = [guid]::NewGuid().ToString('D')
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @(
            @{ Type = 1; Name = 'contoso_widget'; Behavior = 0 }
        )
        $script:targetRows = @(
            [pscustomobject]@{
                solutioncomponentid = $rootRowId; solutionid = $script:solutionId
                componenttype = 1; objectid = $script:tableId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            }
            [pscustomobject]@{
                solutioncomponentid = [guid]::NewGuid().ToString('D'); solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $rootRowId; rootcomponentbehavior = 0; ismetadata = $true
            }
        )
        $script:summaryRows = @(
            [pscustomobject]@{ msdyn_componenttype = 1; msdyn_objectid = $script:tableId; msdyn_schemaname = 'contoso_widget' }
        )

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items.Count | Should -Be 1
        $plan.Items[0].StaleReason | Should -Be 'UnassessableChildComponentType'
        $plan.Items[0].Action | Should -Be 'RemoveOnly'
        $plan.Items[0].Reason | Should -Match 'does not understand'
        Should -Invoke Remove-DataverseSolutionComponent -Times 1 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'skips a system table child that the package extractor does not enumerate' {
        $rootRowId = [guid]::NewGuid().ToString('D')
        $systemAttrId = [guid]::NewGuid()
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @(
            @{ Type = 1; Name = 'contoso_widget'; Behavior = 0 }
        )
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $rootRowId; solutionid = $script:solutionId
                componenttype = 1; objectid = $script:tableId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'contoso_widget'; MetadataId = $script:tableId; SchemaName = 'ContosoWidget'
                PrimaryIdAttribute = 'contoso_widgetid'; PrimaryNameAttribute = 'contoso_name'
            })
        $script:attributeMetadata = @([pscustomobject]@{
                MetadataId = $systemAttrId; LogicalName = 'versionnumber'; IsCustomAttribute = $false
            })
        Mock Get-DataverseSolutionComponent {
            return @([pscustomobject]@{
                    ObjectId = 'versionnumber'; ComponentType = 2; ComponentTypeName = 'Attribute'
                    Behavior = 'IncludeSubcomponents'; IsSubcomponent = $true
                    ParentComponentType = 1; ParentTableName = 'contoso_widget'
                })
        }

        $plan = Get-AlmUnmanagedCleanupPlan -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Delete

        $plan.Items.Count | Should -Be 0
    }

    It 'resolves an implied custom table child and deletes it without unlinking membership' {
        $rootRowId = [guid]::NewGuid().ToString('D')
        $removedId = [guid]::NewGuid()
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @(
            @{ Type = 1; Name = 'contoso_widget'; Behavior = 0 }
        )
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $rootRowId; solutionid = $script:solutionId
                componenttype = 1; objectid = $script:tableId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'contoso_widget'; MetadataId = $script:tableId; SchemaName = 'ContosoWidget'
                PrimaryIdAttribute = 'contoso_widgetid'; PrimaryNameAttribute = 'contoso_name'
                IsCustomEntity = $true; IsManaged = $false
            })
        $script:attributeMetadata = @([pscustomobject]@{
                MetadataId = $removedId; LogicalName = 'contoso_removed'; SchemaName = 'contoso_Removed'
                IsCustomAttribute = $true; IsManaged = $false
            })
        Mock Get-DataverseSolutionComponent {
            return @([pscustomobject]@{
                    ObjectId = 'contoso_Removed'; ComponentType = 2; ComponentTypeName = 'Attribute'
                    Behavior = 'IncludeSubcomponents'; IsSubcomponent = $true
                    ParentComponentType = 1; ParentTableName = 'contoso_widget'
                })
        }

        $removePlan = Get-AlmUnmanagedCleanupPlan -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Remove
        $removePlan.Items.Count | Should -Be 1
        $removePlan.Items[0].HasExplicitMembership | Should -BeFalse
        $removePlan.Items[0].Action | Should -Be 'Skip'

        $deletePlan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete
        $deletePlan.Items.Count | Should -Be 1
        $deletePlan.Items[0].Action | Should -Be 'Delete'
        $deletePlan.Items[0].DeletePrimitive.Kind | Should -Be 'AttributeMetadata'
        $deletePlan.Items[0].DeletePrimitive.AttributeName | Should -Be 'contoso_removed'
        Should -Invoke Remove-DataverseSolutionComponent -Times 0 -Exactly
        Should -Invoke Remove-DataverseAttributeMetadata -Times 1 -Exactly
    }

    It 'removes but does not delete a stale component with a blocking dependency' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $script:definitionRows = @([pscustomobject]@{
                solutioncomponenttype = 29; name = 'Workflow'; primaryentityname = 'workflow'; ismetadata = $false
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'workflow'; PrimaryIdAttribute = 'workflowid'; PrimaryNameAttribute = 'name'
            })
        $script:recordExists = $true
        Mock Get-DataverseComponentDependency { return @([pscustomobject]@{ ObjectId = 'dependent' }) }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items[0].HasDependency | Should -BeTrue
        $plan.Items[0].Action | Should -Be 'RemoveOnly'
        Should -Invoke Remove-DataverseSolutionComponent -Times 1 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'deletes a stale table using the live entity metadata primitive' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 1; objectid = $script:tableId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'contoso_widget'; MetadataId = $script:tableId; SchemaName = 'ContosoWidget'
                PrimaryIdAttribute = 'contoso_widgetid'; PrimaryNameAttribute = 'contoso_name'
                IsCustomEntity = $true; IsManaged = $false
            })
        # The table root does not need a candidate summary alias when metadata resolves its ID.
        Mock Get-DataverseRecord {
            if ($TableName -eq 'msdyn_solutioncomponentsummary') { return @() }
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = $script:solutionId; uniquename = 'Example'; ismanaged = $false } }
                'solutioncomponent' { return $script:targetRows }
                'solutioncomponentdefinition' { return @() }
                'msdyn_solutioncomponentcountsummary' { return @() }
                'msdyn_componentlayer' { return @() }
                default { return @() }
            }
        }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items.Count | Should -Be 1
        $plan.Items[0].Action | Should -Be 'Delete'
        $plan.Items[0].DeletePrimitive.Kind | Should -Be 'EntityMetadata'
        $plan.Items[0].DeletePrimitive.EntityName | Should -Be 'contoso_widget'
        Should -Invoke Remove-DataverseEntityMetadata -Times 1 -Exactly -ParameterFilter { $EntityName -eq 'contoso_widget' }
    }

    It 'deletes stale relationship and option set metadata through their live primitives' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $relId = [guid]::NewGuid()
        $optionSetId = [guid]::NewGuid()
        $script:targetRows = @(
            [pscustomobject]@{
                solutioncomponentid = [guid]::NewGuid(); solutionid = $script:solutionId
                componenttype = 10; objectid = $relId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            }
            [pscustomobject]@{
                solutioncomponentid = [guid]::NewGuid(); solutionid = $script:solutionId
                componenttype = 9; objectid = $optionSetId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            }
        )
        Mock Get-DataverseRelationshipMetadata {
            return @([pscustomobject]@{ MetadataId = $relId; SchemaName = 'contoso_widget_contact'; IsCustomRelationship = $true; IsManaged = $false })
        }
        Mock Get-DataverseOptionSetMetadata {
            return @([pscustomobject]@{ MetadataId = $optionSetId; Name = 'contoso_status'; IsCustomOptionSet = $true; IsManaged = $false })
        }
        Mock Get-DataverseRecord {
            if ($TableName -eq 'msdyn_solutioncomponentsummary') { return @() }
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = $script:solutionId; uniquename = 'Example'; ismanaged = $false } }
                'solutioncomponent' { return $script:targetRows }
                'solutioncomponentdefinition' { return @() }
                'msdyn_solutioncomponentcountsummary' { return @() }
                'msdyn_componentlayer' { return @() }
                default { return @() }
            }
        }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        @($plan.Items | Where-Object { $_.ComponentType -eq 10 })[0].DeletePrimitive.Kind | Should -Be 'RelationshipMetadata'
        @($plan.Items | Where-Object { $_.ComponentType -eq 9 })[0].DeletePrimitive.Kind | Should -Be 'OptionSetMetadata'
        Should -Invoke Remove-DataverseRelationshipMetadata -Times 1 -Exactly -ParameterFilter { $SchemaName -eq 'contoso_widget_contact' }
        Should -Invoke Remove-DataverseOptionSetMetadata -Times 1 -Exactly -ParameterFilter { $Name -eq 'contoso_status' }
    }

    It 'deletes a stale entity key through its metadata primitive' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $keyId = [guid]::NewGuid()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 14; objectid = $keyId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true
            })
        $script:definitionRows = @([pscustomobject]@{
                solutioncomponenttype = 14; name = 'Entity Key'; primaryentityname = 'contoso_widget'; ismetadata = $true
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'contoso_widget'; MetadataId = $script:tableId; SchemaName = 'ContosoWidget'
                PrimaryIdAttribute = 'contoso_widgetid'; PrimaryNameAttribute = 'contoso_name'
                IsCustomEntity = $true; IsManaged = $false
            })
        Mock Get-DataverseEntityKeyMetadata {
            return @([pscustomobject]@{ MetadataId = $keyId; LogicalName = 'contoso_widget_key'; IsManaged = $false })
        }
        Mock Get-DataverseRecord {
            if ($TableName -eq 'msdyn_solutioncomponentsummary') { return @() }
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = $script:solutionId; uniquename = 'Example'; ismanaged = $false } }
                'solutioncomponent' { return $script:targetRows }
                'solutioncomponentdefinition' { return $script:definitionRows }
                'msdyn_solutioncomponentcountsummary' { return @() }
                'msdyn_componentlayer' { return @() }
                default { return @() }
            }
        }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items.Count | Should -Be 1
        $plan.Items[0].DeletePrimitive.Kind | Should -Be 'EntityKeyMetadata'
        $plan.Items[0].DeletePrimitive.KeyName | Should -Be 'contoso_widget_key'
        Should -Invoke Remove-DataverseEntityKeyMetadata -Times 1 -Exactly
    }

    It 'resolves the table from the type count summary when no definition or summary row exists' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $recordId = [guid]::NewGuid()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $recordId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'workflow'; ObjectTypeCode = 4703
                PrimaryIdAttribute = 'workflowid'; PrimaryNameAttribute = 'name'
            })
        Mock Get-DataverseRecord {
            if ($TableName -eq 'msdyn_solutioncomponentsummary') { return @() }
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = $script:solutionId; uniquename = 'Example'; ismanaged = $false } }
                'solutioncomponent' { return $script:targetRows }
                'solutioncomponentdefinition' { return @() }
                'msdyn_solutioncomponentcountsummary' {
                    return @([pscustomobject]@{ msdyn_componenttype = 29; msdyn_primaryentityname = 'workflow'; msdyn_total = 1 })
                }
                'msdyn_componentlayer' { return @() }
                'workflow' { return @([pscustomobject]@{ workflowid = $recordId }) }
                default { return @() }
            }
        }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items.Count | Should -Be 1
        $plan.Items[0].MappingSource | Should -Be 'msdyn_solutioncomponentcountsummary'
        $plan.Items[0].DeletePrimitive.Kind | Should -Be 'Record'
        Should -Invoke Remove-DataverseRecord -Times 1 -Exactly -ParameterFilter { $TableName -eq 'workflow' }
    }

    It 'writes a cleanup report and verifies that removed membership no longer appears' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $reportPath = Join-Path $TestDrive 'cleanup/report.json'
        Mock Remove-DataverseSolutionComponent { $script:targetRows = @() }

        $report = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Remove -ReportPath $reportPath

        $report.Summary.Removed | Should -Be 1
        $report.Verification.Status | Should -Be 'Passed'
        (Test-Path -LiteralPath $reportPath) | Should -BeTrue
        $saved = Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json
        $saved.Items[0].Outcome | Should -Be 'Removed'
        $saved.Verification.Status | Should -Be 'Passed'
    }

    It 'saves the report and throws when verification still finds a removable stale component' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $reportPath = Join-Path $TestDrive 'cleanup/failed-verify.json'

        { Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Remove -ReportPath $reportPath } |
            Should -Throw '*verification failed*'

        $saved = Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json
        $saved.Verification.Status | Should -Be 'Failed'
    }

    It 'records a failed item in the report before throwing' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $reportPath = Join-Path $TestDrive 'cleanup/failed-item.json'
        Mock Remove-DataverseSolutionComponent { throw 'remove denied' }

        { Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Remove -ReportPath $reportPath -SkipVerification } |
            Should -Throw '*1 component operation*'

        $saved = Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json
        $saved.Summary.Failed | Should -Be 1
        $saved.Items[0].Error | Should -Match 'remove denied'
    }

    It 'builds the read-only cleanup preview with both mode actions' {
        $artifactPath = Join-Path $TestDrive 'preview-artifact'
        New-Item -ItemType Directory -Path (Join-Path $artifactPath 'solutions') -Force | Out-Null
        New-AlmCleanupSolutionFile -Path (Join-Path $artifactPath 'solutions/Example.zip') -RootComponents @()
        $config = @{
            solutions = @(
                @{ name = 'Example'; unmanagedCleanup = 'Delete' }
                @{ name = 'Missing' }
            )
        }
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $script:definitionRows = @([pscustomobject]@{
                solutioncomponenttype = 29; name = 'Workflow'; primaryentityname = 'workflow'; ismetadata = $false
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'workflow'; PrimaryIdAttribute = 'workflowid'; PrimaryNameAttribute = 'name'
            })
        $script:recordExists = $true

        $preview = Get-AlmUnmanagedCleanupPreview -SolutionNames @('Example', 'Missing') -CandidateArtifactsPath $artifactPath -CandidateConfiguration $config

        $preview.Preview | Should -BeTrue
        $preview.Status | Should -Be 'PartiallyAssessed'
        $example = @($preview.Solutions | Where-Object Solution -eq 'Example')[0]
        $example.ConfiguredMode | Should -Be 'Delete'
        $example.Items[0].RemoveAction | Should -Be 'Remove'
        $example.Items[0].DeleteAction | Should -Be 'Delete'
        $example.Items[0].DeletePrimitive | Should -Be 'Record'
        $missing = @($preview.Solutions | Where-Object Solution -eq 'Missing')[0]
        $missing.Status | Should -Be 'NotAssessed'
        $missing.Reason | Should -Match 'was not found'
    }

    It 'renders the unmanaged cleanup preview Markdown section and unsupported status' {
        $report = [pscustomobject]@{
            DeploymentImpact = [pscustomobject]@{
                UnmanagedCleanup = [pscustomobject]@{
                    Preview = $true; Status = 'PartiallyAssessed'
                    Solutions = @([pscustomobject]@{
                            Solution = 'Example'; ConfiguredMode = 'Delete'; Status = 'PartiallyAssessed'
                            TargetInstalled = $true; TargetManaged = $false; Reason = 'Some stale component types could not be assessed.'
                            Items = @(
                                [pscustomobject]@{
                                    ComponentType = 2; ObjectId = 'id'; ComponentName = 'contoso_removed'; DataverseTable = 'contoso_widget'
                                    HasExplicitMembership = $false; Shared = $false; RemoveAction = 'Skip'; DeleteAction = 'Delete'
                                    DeletePrimitive = 'AttributeMetadata'; Reason = ''; Unassessable = $false
                                }
                                [pscustomobject]@{
                                    ComponentType = 29; ObjectId = 'id2'; ComponentName = 'future_child'; DataverseTable = ''
                                    HasExplicitMembership = $true; Shared = $true; RemoveAction = 'RemoveOnlyShared'; DeleteAction = 'RemoveOnlyShared'
                                    DeletePrimitive = ''; Reason = 'Component belongs to another solution.'; Unassessable = $true
                                }
                            )
                        })
                }
            }
        }
        $lines = [System.Collections.Generic.List[string]]::new()

        Add-AnalysisUnmanagedCleanupReportSection -Lines $lines -Report $report

        $markdown = $lines -join "`n"
        $markdown | Should -Match '### Unmanaged component cleanup preview'
        $markdown | Should -Match '\*\*PREVIEW:\*\*'
        $markdown | Should -Match 'Partially assessed'
        $markdown | Should -Match 'AttributeMetadata'
        $markdown | Should -Match 'Component belongs to another solution'
        $markdown | Should -Match 'Implied by table'
        $markdown | Should -Match 'shared'
    }

    It 'maps a newly added record-backed component type from solutioncomponentdefinition' {
        $newId = [guid]::NewGuid()
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 98765; objectid = $newId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $script:definitionRows = @([pscustomobject]@{
                solutioncomponenttype = 98765; name = 'Future Component'; primaryentityname = 'contoso_future'; ismetadata = $false
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'contoso_future'; ObjectTypeCode = 98765
                PrimaryIdAttribute = 'contoso_futureid'; PrimaryNameAttribute = 'contoso_name'
            })
        Mock Get-DataverseRecord {
            if ($TableName -eq 'msdyn_solutioncomponentsummary') { return @() }
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = $script:solutionId; uniquename = 'Example'; ismanaged = $false } }
                'solutioncomponent' { return $script:targetRows }
                'solutioncomponentdefinition' { return $script:definitionRows }
                'msdyn_solutioncomponentcountsummary' { return @() }
                'msdyn_componentlayer' { return @() }
                'contoso_future' { return @([pscustomobject]@{ contoso_futureid = $newId }) }
                default { return @() }
            }
        }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items.Count | Should -Be 1
        $plan.Items[0].DataverseTable | Should -Be 'contoso_future'
        $plan.Items[0].DeletePrimitive.Kind | Should -Be 'Record'
        $plan.Items[0].Action | Should -Be 'Delete'
        Should -Invoke Remove-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'contoso_future' -and $Id -eq $newId
        }
    }

    It 'keeps environment variables and connection references discovered outside solution.xml' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $envVarId = [guid]::NewGuid()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 380; objectid = $envVarId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        Mock Get-DataverseSolutionFileComponent {
            return @([pscustomobject]@{
                    ComponentType = 380; ObjectId = $envVarId.ToString(); IsSubcomponent = $false; Behavior = 'IncludeSubcomponents'
                })
        }

        $plan = Get-AlmUnmanagedCleanupPlan -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Delete

        $plan.Items.Count | Should -Be 0
    }

    It 'fails closed when shared membership or layer queries throw' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $script:definitionRows = @([pscustomobject]@{
                solutioncomponenttype = 29; name = 'Workflow'; primaryentityname = 'workflow'; ismetadata = $false
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'workflow'; PrimaryIdAttribute = 'workflowid'; PrimaryNameAttribute = 'name'
            })
        $script:recordExists = $true
        Mock Get-DataverseRecord {
            if ($TableName -eq 'msdyn_solutioncomponentsummary') { return @() }
            if ($TableName -eq 'solutioncomponent' -and $FilterValues.ContainsKey('objectid')) { throw 'membership query denied' }
            if ($TableName -eq 'msdyn_componentlayer') { throw 'layer query denied' }
            switch ($TableName) {
                'solution' { return [pscustomobject]@{ solutionid = $script:solutionId; uniquename = 'Example'; ismanaged = $false } }
                'solutioncomponent' { return $script:targetRows }
                'solutioncomponentdefinition' { return $script:definitionRows }
                'msdyn_solutioncomponentcountsummary' { return @() }
                default {
                    if ($TableName -eq 'workflow') { return @([pscustomobject]@{ workflowid = $script:staleWorkflowId }) }
                    return @()
                }
            }
        }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items[0].Action | Should -Be 'RemoveOnly'
        $plan.Items[0].DeletePrimitive | Should -BeNullOrEmpty
        $plan.Items[0].Reason | Should -Match 'Could not verify'
        Should -Invoke Remove-DataverseSolutionComponent -Times 1 -Exactly
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'fails closed when the dependency query throws' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $script:targetRows = @([pscustomobject]@{
                solutioncomponentid = $script:rootComponentId; solutionid = $script:solutionId
                componenttype = 29; objectid = $script:staleWorkflowId
                rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
            })
        $script:definitionRows = @([pscustomobject]@{
                solutioncomponenttype = 29; name = 'Workflow'; primaryentityname = 'workflow'; ismetadata = $false
            })
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'workflow'; PrimaryIdAttribute = 'workflowid'; PrimaryNameAttribute = 'name'
            })
        $script:recordExists = $true
        Mock Get-DataverseComponentDependency { throw 'dependency query denied' }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items[0].Action | Should -Be 'RemoveOnly'
        $plan.Items[0].Reason | Should -Match 'dependencies'
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'blocks deletion of system or managed metadata primitives' {
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @()
        $systemTableId = [guid]::NewGuid()
        $customTableId = [guid]::NewGuid()
        $attrId = [guid]::NewGuid()
        $relId = [guid]::NewGuid()
        $optionSetId = [guid]::NewGuid()
        $keyId = [guid]::NewGuid()
        $script:targetRows = @(
            [pscustomobject]@{ solutioncomponentid = [guid]::NewGuid(); solutionid = $script:solutionId; componenttype = 1; objectid = $systemTableId; rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true }
            [pscustomobject]@{ solutioncomponentid = [guid]::NewGuid(); solutionid = $script:solutionId; componenttype = 2; objectid = $attrId; rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true }
            [pscustomobject]@{ solutioncomponentid = [guid]::NewGuid(); solutionid = $script:solutionId; componenttype = 10; objectid = $relId; rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true }
            [pscustomobject]@{ solutioncomponentid = [guid]::NewGuid(); solutionid = $script:solutionId; componenttype = 9; objectid = $optionSetId; rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true }
            [pscustomobject]@{ solutioncomponentid = [guid]::NewGuid(); solutionid = $script:solutionId; componenttype = 14; objectid = $keyId; rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true }
        )
        $script:summaryRows = @(
            [pscustomobject]@{ msdyn_componenttype = 1; msdyn_objectid = $systemTableId; msdyn_schemaname = 'systemtable'; msdyn_name = 'System Table' }
            [pscustomobject]@{ msdyn_componenttype = 2; msdyn_objectid = $attrId; msdyn_schemaname = 'systemcol'; msdyn_name = 'systemcol'; msdyn_primaryentityname = 'contoso_widget' }
            [pscustomobject]@{ msdyn_componenttype = 14; msdyn_objectid = $keyId; msdyn_schemaname = 'systemkey'; msdyn_name = 'systemkey'; msdyn_primaryentityname = 'systemtable' }
        )
        $script:definitionRows = @(
            [pscustomobject]@{ solutioncomponenttype = 1; name = 'Entity'; primaryentityname = 'systemtable'; ismetadata = $true }
            [pscustomobject]@{ solutioncomponenttype = 2; name = 'Attribute'; primaryentityname = 'contoso_widget'; ismetadata = $true }
            [pscustomobject]@{ solutioncomponenttype = 10; name = 'Relationship'; primaryentityname = 'contoso_widget'; ismetadata = $true }
            [pscustomobject]@{ solutioncomponenttype = 9; name = 'OptionSet'; primaryentityname = 'contoso_widget'; ismetadata = $true }
            [pscustomobject]@{ solutioncomponenttype = 14; name = 'EntityKey'; primaryentityname = 'systemtable'; ismetadata = $true }
        )
        $script:entityMetadata = @(
            [pscustomobject]@{ LogicalName = 'systemtable'; MetadataId = $systemTableId; SchemaName = 'SystemTable'; IsCustomEntity = $false; IsManaged = $false; PrimaryIdAttribute = 'systemtableid'; PrimaryNameAttribute = 'name' }
            [pscustomobject]@{ LogicalName = 'contoso_widget'; MetadataId = $customTableId; SchemaName = 'ContosoWidget'; IsCustomEntity = $true; IsManaged = $false; PrimaryIdAttribute = 'contoso_widgetid'; PrimaryNameAttribute = 'contoso_name' }
        )
        $script:attributeMetadata = @([pscustomobject]@{ MetadataId = $attrId; LogicalName = 'systemcol'; IsCustomAttribute = $false; IsManaged = $false })
        Mock Get-DataverseRelationshipMetadata { return @([pscustomobject]@{ MetadataId = $relId; SchemaName = 'system_rel'; IsCustomRelationship = $false; IsManaged = $false }) }
        Mock Get-DataverseOptionSetMetadata { return @([pscustomobject]@{ MetadataId = $optionSetId; Name = 'system_options'; IsCustomOptionSet = $false; IsManaged = $false }) }
        Mock Get-DataverseEntityKeyMetadata { return @([pscustomobject]@{ MetadataId = $keyId; LogicalName = 'systemkey'; IsManaged = $false }) }

        $plan = Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -SkipVerification -Mode Delete

        $plan.Items.Count | Should -Be 5
        foreach ($item in $plan.Items) {
            $item.Action | Should -Be 'RemoveOnly'
            $item.DeletePrimitive | Should -BeNullOrEmpty
        }
        Should -Invoke Remove-DataverseEntityMetadata -Times 0 -Exactly
        Should -Invoke Remove-DataverseAttributeMetadata -Times 0 -Exactly
        Should -Invoke Remove-DataverseRelationshipMetadata -Times 0 -Exactly
        Should -Invoke Remove-DataverseOptionSetMetadata -Times 0 -Exactly
        Should -Invoke Remove-DataverseEntityKeyMetadata -Times 0 -Exactly
    }

    It 'marks retained-table children unassessable when the package extractor is unavailable' {
        $rootRowId = [guid]::NewGuid().ToString('D')
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @(
            @{ Type = 1; Name = 'contoso_widget'; Behavior = 0 }
        )
        $script:targetRows = @(
            [pscustomobject]@{ solutioncomponentid = $rootRowId; solutionid = $script:solutionId; componenttype = 1; objectid = $script:tableId; rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true }
            [pscustomobject]@{ solutioncomponentid = [guid]::NewGuid().ToString('D'); solutionid = $script:solutionId; componenttype = 2; objectid = $script:staleAttributeId; rootsolutioncomponentid = $rootRowId; rootcomponentbehavior = 0; ismetadata = $true }
        )
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'contoso_widget'; MetadataId = $script:tableId; SchemaName = 'ContosoWidget'
                PrimaryIdAttribute = 'contoso_widgetid'; PrimaryNameAttribute = 'contoso_name'
                IsCustomEntity = $true; IsManaged = $false
            })
        $script:attributeMetadata = @([pscustomobject]@{
                MetadataId = $script:staleAttributeId; LogicalName = 'contoso_removed'; IsCustomAttribute = $true; IsManaged = $false
            })
        Mock Get-DataverseSolutionFileComponent { throw 'extractor failed' }
        $plan = Get-AlmUnmanagedCleanupPlan -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Delete

        $plan.Items.Count | Should -Be 1
        $plan.Items[0].StaleReason | Should -Be 'UnassessableChildExtractionUnavailable'
        $plan.Items[0].Action | Should -Be 'RemoveOnly'
        $plan.Items[0].Reason | Should -Match 'extractor is unavailable'
    }

    It 'fails verification when a RemoveOnly item remains in Delete mode' {
        $rootRowId = [guid]::NewGuid().ToString('D')
        New-AlmCleanupSolutionFile -Path $script:solutionFile -RootComponents @(
            @{ Type = 1; Name = 'contoso_widget'; Behavior = 0 }
        )
        $script:targetRows = @(
            [pscustomobject]@{ solutioncomponentid = $rootRowId; solutionid = $script:solutionId; componenttype = 1; objectid = $script:tableId; rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $true }
            [pscustomobject]@{ solutioncomponentid = [guid]::NewGuid().ToString('D'); solutionid = $script:solutionId; componenttype = 29; objectid = $script:staleWorkflowId; rootsolutioncomponentid = $rootRowId; rootcomponentbehavior = 0; ismetadata = $true }
        )
        $script:entityMetadata = @([pscustomobject]@{
                LogicalName = 'contoso_widget'; MetadataId = $script:tableId; SchemaName = 'ContosoWidget'
                PrimaryIdAttribute = 'contoso_widgetid'; PrimaryNameAttribute = 'contoso_name'
                IsCustomEntity = $true; IsManaged = $false
            })

        { Invoke-AlmUnmanagedCleanup -SolutionName 'Example' -SolutionFile $script:solutionFile -Mode Delete } |
            Should -Throw '*verification failed*'
    }

    It 'reports an invalid configured cleanup mode as NotAssessed in the preview' {
        $artifactPath = Join-Path $TestDrive 'invalid-mode-artifact'
        New-Item -ItemType Directory -Path (Join-Path $artifactPath 'solutions') -Force | Out-Null
        New-AlmCleanupSolutionFile -Path (Join-Path $artifactPath 'solutions/Example.zip') -RootComponents @()
        $config = @{ solutions = @(@{ name = 'Example'; unmanagedCleanup = 'Bogus' }) }

        $preview = Get-AlmUnmanagedCleanupPreview -SolutionNames @('Example') -CandidateArtifactsPath $artifactPath -CandidateConfiguration $config

        $preview.Status | Should -Be 'PartiallyAssessed'
        $preview.Solutions[0].Status | Should -Be 'NotAssessed'
        $preview.Solutions[0].Reason | Should -Match 'unmanagedCleanup.*invalid'
    }
}
