BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $script:exportScript = Join-Path $repoRoot 'pipelines/scripts/export.ps1'
    # Snapshot generated XML and mapping/pathspec calls inside the mocks: export deletes its
    # mapping files on return. Reset the shared capture below to isolate each regression case.
    if (-not ('AlmExportMappingTestCapture' -as [type])) {
        Add-Type -TypeDefinition @'
public static class AlmExportMappingTestCapture
{
    public static string MappingPath { get; set; }
    public static string MappingXml { get; set; }
    public static bool ExistingSourceRepaired { get; set; }
    public static readonly System.Collections.Generic.List<string> CompressionMappingPaths = new System.Collections.Generic.List<string>();
    public static readonly System.Collections.Generic.List<string> GitStatusArguments = new System.Collections.Generic.List<string>();
}
'@
    }
    function Export-DataverseSolution {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($SolutionName, $OutFolder, [switch]$UnpackMsApp, $MappingFile)
    }
    function Compress-DataverseSolutionFile {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($PackageType, $OutputPath, $Path, $MappingFile)
    }
    function Compare-DataverseSolutionComponents {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([switch]$FileToFile, $SolutionFile, $TargetSolutionFile, [switch]$TestIfAdditive)
    }
    function Set-DataverseSolution {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($UniqueName, $Version)
    }
    function Get-DataverseConnection {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([switch]$GetDefault)
    }
    function Register-AlmSolutionVersion {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($RepositoryPath, $SolutionName, $Version, $IsAdditive)
    }
    function git {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Command', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RemainingArguments', Justification = 'The mapping regression mock inspects git pathspec arguments.')]
        param($Command, [Parameter(ValueFromRemainingArguments = $true)][string[]]$RemainingArguments)
    }
    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($TableName, $FetchXml, $Columns, $FilterValues, $ActiveOnly, $OrderBy, $Top)
    }
    function Set-DataverseRecordsFolder {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty mock stub; Pester replaces the body and no Dataverse write occurs.')]
        [CmdletBinding()]
        param($OutputPath, [Parameter(ValueFromPipeline = $true)]$InputObject, $Connection, [switch]$withdeletions, $idproperties)

        process { }
        end { }
    }
    function Connect-PnPOnline {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([string]$Url, [string]$ClientId, [string]$Tenant, [switch]$FederatedIdentity, [switch]$AzureADWorkloadIdentity)
    }
    function Get-PnPSiteTemplate {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([string]$Out, [string[]]$Handlers, [switch]$Force)
    }
    function Invoke-PnPSiteTemplate {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([string]$Path)
    }
}

Describe 'Export and version changes' {
    BeforeEach {
        $script:savedExportExitCode = $global:LASTEXITCODE
        $fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:exportSource = Join-Path $fixtureRoot 'source'
        $script:exportArtifacts = Join-Path $fixtureRoot 'artifacts'
        $script:exportTemp = Join-Path $fixtureRoot 'temp'
        New-Item -ItemType Directory -Path $script:exportSource, $script:exportArtifacts, $script:exportTemp -Force | Out-Null
        # Sequential mode keeps Dataverse and reservation calls in Pester's mocked runspace.
        # The branch base maps to Major.Build, so 1.2.3.4 already matches the configured 1.3.
        Set-Content (Join-Path $script:exportSource 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); hooks = @{}; export = @{ parallel = `$false }; buildVersion = @{ default = '1.3'; branches = @{} } }"
        Mock Export-DataverseSolution {
            if (-not [string]::IsNullOrWhiteSpace($MappingFile)) {
                [AlmExportMappingTestCapture]::MappingPath = $MappingFile
                [AlmExportMappingTestCapture]::MappingXml = Get-Content -LiteralPath $MappingFile -Raw
            }
            New-Item -ItemType Directory -Path (Join-Path $OutFolder 'Other') -Force | Out-Null
            Set-Content (Join-Path $OutFolder 'Other/Solution.xml') -Value '<ImportExportXml><SolutionManifest><Version>1.2.3.4</Version></SolutionManifest></ImportExportXml>'
        }
        Mock Compress-DataverseSolutionFile {
            if (-not [string]::IsNullOrWhiteSpace($MappingFile)) { [AlmExportMappingTestCapture]::CompressionMappingPaths.Add($MappingFile) }
            Set-Content -LiteralPath $OutputPath -Value 'packed'
        }
        Mock Compare-DataverseSolutionComponents { $true }
        Mock Get-DataverseConnection { $null }
        Mock Set-DataverseSolution {}
        Mock Register-AlmSolutionVersion { $Version }
        Mock git { $global:LASTEXITCODE = 0; ' M solutions/Example/Other/Solution.xml' }
        $script:capturedWarnings = @()
        [AlmExportMappingTestCapture]::MappingPath = $null
        [AlmExportMappingTestCapture]::MappingXml = $null
        [AlmExportMappingTestCapture]::ExistingSourceRepaired = $false
        [AlmExportMappingTestCapture]::CompressionMappingPaths.Clear()
        [AlmExportMappingTestCapture]::GitStatusArguments.Clear()
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedExportExitCode
    }

    It 'increments the revision for a first export' {
        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -EnvironmentName TEST -BranchName main -DefaultBranchName main
        Should -Invoke Export-DataverseSolution -Times 1 -Exactly -ParameterFilter { $SolutionName -eq 'Example' -and $UnpackMsApp }
        Should -Invoke Set-DataverseSolution -Times 1 -Exactly -ParameterFilter { $UniqueName -eq 'Example' -and $Version -eq '1.2.3.5' }
        Should -Invoke Register-AlmSolutionVersion -Times 1 -Exactly -ParameterFilter { $SolutionName -eq 'Example' -and $Version.ToString() -eq '1.2.3.5' -and $IsAdditive }
        Should -Invoke Compare-DataverseSolutionComponents -Times 0 -Exactly
        [xml]$xml = Get-Content (Join-Path $script:exportSource 'solutions/Example/Other/Solution.xml') -Raw
        $xml.ImportExportXml.SolutionManifest.Version | Should -Be '1.2.3.5'
        Test-Path -LiteralPath $script:exportTemp -PathType Container | Should -BeTrue
    }

    It 'repairs agent attachment source before comparing existing source and after unpacking' {
        $expectedName = 'references%2FOrders%2C%20Subscriptions%20%231.md'
        $decodedRelative = 'references/Orders, Subscriptions #1.md'
        $existingComponentPath = Join-Path $script:exportSource 'solutions/Example/botcomponents/comp'
        $existingLegacyFile = Join-Path (Join-Path $existingComponentPath 'filedata') $decodedRelative
        New-Item -ItemType Directory -Path (Split-Path -Parent $existingLegacyFile) -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $existingComponentPath 'botcomponent.xml') -Value '<botcomponent><filedata>references%2FOrders%2C%20Subscriptions%20%231.md</filedata></botcomponent>' -NoNewline
        Set-Content -LiteralPath $existingLegacyFile -Value 'existing attachment' -NoNewline
        Mock Compress-DataverseSolutionFile {
            $encodedPath = Join-Path $Path 'botcomponents/comp/filedata/references%2FOrders%2C%20Subscriptions%20%231.md'
            if (Test-Path -LiteralPath $encodedPath) { [AlmExportMappingTestCapture]::ExistingSourceRepaired = $true }
            Set-Content -LiteralPath $OutputPath -Value 'packed'
        }
        Mock Export-DataverseSolution {
            New-Item -ItemType Directory -Path (Join-Path $OutFolder 'Other'), (Join-Path $OutFolder 'botcomponents/comp/filedata/references') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $OutFolder 'Other/Solution.xml') -Value '<ImportExportXml><SolutionManifest><Version>1.2.3.4</Version></SolutionManifest></ImportExportXml>'
            Set-Content -LiteralPath (Join-Path $OutFolder 'botcomponents/comp/botcomponent.xml') -Value '<botcomponent><filedata>references%2FOrders%2C%20Subscriptions%20%231.md</filedata></botcomponent>' -NoNewline
            Set-Content -LiteralPath (Join-Path $OutFolder "botcomponents/comp/filedata/$decodedRelative") -Value 'unpacked attachment' -NoNewline
        }

        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -EnvironmentName TEST -BranchName main -DefaultBranchName main

        [AlmExportMappingTestCapture]::ExistingSourceRepaired | Should -BeTrue
        $finalFiledata = Join-Path $script:exportSource 'solutions/Example/botcomponents/comp/filedata'
        Test-Path -LiteralPath (Join-Path $finalFiledata $expectedName) | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $finalFiledata $decodedRelative) | Should -BeFalse
    }

    It 'keeps decoded agent attachment source when the workaround is disabled' {
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    hooks = @{}
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
    workarounds = @{ agentFileAttachmentPaths = $false }
}
'@
        Mock Export-DataverseSolution {
            New-Item -ItemType Directory -Path (Join-Path $OutFolder 'Other'), (Join-Path $OutFolder 'botcomponents/comp/filedata/references') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $OutFolder 'Other/Solution.xml') -Value '<ImportExportXml><SolutionManifest><Version>1.2.3.4</Version></SolutionManifest></ImportExportXml>'
            Set-Content -LiteralPath (Join-Path $OutFolder 'botcomponents/comp/botcomponent.xml') -Value '<botcomponent><filedata>references%2FOrders%2C%20Subscriptions%20%231.md</filedata></botcomponent>' -NoNewline
            Set-Content -LiteralPath (Join-Path $OutFolder 'botcomponents/comp/filedata/references/Orders, Subscriptions #1.md') -Value 'unpacked attachment' -NoNewline
        }

        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -EnvironmentName TEST -BranchName main -DefaultBranchName main

        $finalFiledata = Join-Path $script:exportSource 'solutions/Example/botcomponents/comp/filedata'
        Test-Path -LiteralPath (Join-Path $finalFiledata 'references/Orders, Subscriptions #1.md') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $finalFiledata 'references%2FOrders%2C%20Subscriptions%20%231.md') | Should -BeFalse
    }

    It 'increments the revision when only a configured code app changes' {
        New-Item -ItemType Directory -Path (Join-Path $script:exportSource 'apps/Portal') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:exportSource 'apps/Portal/main.js') -Value 'changed'
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; codeApps = @('apps/Portal') })
    hooks = @{}
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
'@
        Mock git {
            $global:LASTEXITCODE = 0
            if ($RemainingArguments -contains 'apps/Portal') {
                [AlmExportMappingTestCapture]::GitStatusArguments.AddRange($RemainingArguments)
                ' M apps/Portal/main.js'
            }
        }

        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main

        [AlmExportMappingTestCapture]::GitStatusArguments | Should -Contain 'apps/Portal'
        Should -Invoke Set-DataverseSolution -Times 1 -Exactly -ParameterFilter { $Version -eq '1.2.3.5' }
    }

    It 'uses inline mappings during sequential export without running build commands' {
        New-Item -ItemType Directory -Path (Join-Path $script:exportSource 'plugins') -Force | Out-Null
        Set-Content (Join-Path $script:exportSource 'plugins/Example.dll') -Value 'plugin'
        # The deliberately unavailable executable makes accidental BUILD work during EXPORT
        # fail, while the existing source file still permits mapping/unpack validation.
        Set-Content (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(@{
            type = 'FileToFile'
            source = 'plugins/Example.dll'
            destination = 'PluginAssemblies/Example.dll'
            buildCommand = @{ name = 'Not run by export'; executable = 'missing-build-tool'; arguments = @() }
        })
    })
    hooks = @{}
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
'@

        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main

        Should -Invoke Export-DataverseSolution -Times 1 -Exactly -ParameterFilter { -not [string]::IsNullOrWhiteSpace($MappingFile) }
        [AlmExportMappingTestCapture]::MappingXml | Should -Match '<Mapping>'
        $mappingXml = [xml][AlmExportMappingTestCapture]::MappingXml
        $mappingXml.Mapping.FileToFile.GetAttribute('map') | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $script:exportSource 'solutions/Example/PluginAssemblies/Example.dll')))
        $mappingXml.Mapping.FileToFile.GetAttribute('to') | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $script:exportSource 'plugins/Example.dll')))
        Test-Path -LiteralPath ([AlmExportMappingTestCapture]::MappingPath) | Should -BeFalse
    }

    It 'detects changes to mapped source files outside the solution directory' {
        New-Item -ItemType Directory -Path (Join-Path $script:exportSource 'plugins'), (Join-Path $script:exportSource 'solutions/Example/Other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:exportSource 'plugins/Example.dll') -Value 'plugin'
        Set-Content -LiteralPath (Join-Path $script:exportSource 'solutions/Example/Other/Solution.xml') -Value '<ImportExportXml><SolutionManifest><Version>1.2.3.4</Version></SolutionManifest></ImportExportXml>'
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(@{
            type = 'FileToFile'
            source = 'plugins/Example.dll'
            destination = 'PluginAssemblies/Example.dll'
        })
    })
    hooks = @{}
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
'@
        # Return a change only if EXPORT asks Git about the mapped source outside solutions;
        # a hard-coded nonempty status would hide regressions in pathspec construction.
        Mock git {
            $global:LASTEXITCODE = 0
            if ($RemainingArguments -contains 'plugins/Example.dll') {
                [AlmExportMappingTestCapture]::GitStatusArguments.AddRange($RemainingArguments)
                ' M plugins/Example.dll'
            }
        }

        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main

        [AlmExportMappingTestCapture]::GitStatusArguments | Should -Contain 'plugins/Example.dll'
        Should -Invoke Compress-DataverseSolutionFile -Times 2 -Exactly
        Should -Invoke Compare-DataverseSolutionComponents -Times 1 -Exactly
        Should -Invoke Set-DataverseSolution -Times 1 -Exactly -ParameterFilter { $Version -eq '1.2.3.5' }
    }

    It 'rejects duplicate solution names before generating sequential mapping files' -ForEach @(
        @{ FirstName = 'Example'; SecondName = 'Example' }
        @{ FirstName = 'Example'; SecondName = 'example' }
    ) {
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @"
@{
    solutions = @(
        @{ name = '$FirstName'; mappings = @(@{ type = 'FileToFile'; source = 'plugins/First.dll'; destination = 'First.dll' }) }
        @{ name = '$SecondName'; mappings = @(@{ type = 'FileToFile'; source = 'plugins/Second.dll'; destination = 'Second.dll' }) }
    )
    hooks = @{}
    export = @{ parallel = `$false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
"@

        {
            & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main
        } | Should -Throw '*Duplicate solution in export configuration*'

        Should -Invoke Export-DataverseSolution -Times 0 -Exactly
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
        [AlmExportMappingTestCapture]::MappingPath | Should -BeNullOrEmpty
    }

    It 'uses inline mappings for old and new packages when comparing export changes' {
        New-Item -ItemType Directory -Path (Join-Path $script:exportSource 'plugins'), (Join-Path $script:exportSource 'solutions/Example') -Force | Out-Null
        Set-Content (Join-Path $script:exportSource 'plugins/Example.dll') -Value 'plugin'
        Set-Content (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(@{
            type = 'FileToFile'
            source = 'plugins/Example.dll'
            destination = 'PluginAssemblies/Example.dll'
        })
    })
    hooks = @{}
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
'@

        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main

        Should -Invoke Compress-DataverseSolutionFile -Times 2 -Exactly -ParameterFilter { -not [string]::IsNullOrWhiteSpace($MappingFile) }
        [AlmExportMappingTestCapture]::CompressionMappingPaths.Count | Should -Be 2
        [AlmExportMappingTestCapture]::CompressionMappingPaths | Should -Contain ([AlmExportMappingTestCapture]::MappingPath)
        Test-Path -LiteralPath ([AlmExportMappingTestCapture]::MappingPath) | Should -BeFalse
    }

    It 'does not require a connection when per-solution hooks are not configured' {
        $result = & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main -PassThru

        $result.Parallel | Should -BeFalse
    }

    It 'runs the preExport hook before exporting SharePoint PnP templates' {
        $eventLogPath = Join-Path $TestDrive 'pnp-export-events.txt'
        $hookPath = Join-Path $script:exportSource 'hooks/pre-export.ps1'
        New-Item -ItemType Directory -Path (Split-Path $hookPath -Parent) -Force | Out-Null
        Set-Content -LiteralPath $hookPath -Value "Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'preExport'"
        $pnpTokenPath = Join-Path $TestDrive 'pnp-federated-token'
        Set-Content -LiteralPath $pnpTokenPath -Value 'test-token'
        $pnpEnvironmentNames = @(
            'SHAREPOINT_SITE_URL'
            'ALM4DATAVERSE_TEST_EVENT_LOG'
            'AZURE_FEDERATED_TOKEN_FILE'
            'AZURE_CLIENT_ID'
            'AZURE_TENANT_ID'
            'AZURE_AUTHORITY_HOST'
            'ACTIONS_ID_TOKEN_REQUEST_URL'
            'ACTIONS_ID_TOKEN_REQUEST_TOKEN'
            'SYSTEM_OIDCREQUESTURI'
            'SYSTEM_ACCESSTOKEN'
            'AZURESUBSCRIPTION_SERVICE_CONNECTION_ID'
            'AZURESUBSCRIPTION_CLIENT_ID'
            'AZURESUBSCRIPTION_TENANT_ID'
        )
        $previousPnpEnvironment = @{}
        foreach ($name in $pnpEnvironmentNames) {
            $previousPnpEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', 'https://contoso.sharepoint.com/sites/core')
        [Environment]::SetEnvironmentVariable('ALM4DATAVERSE_TEST_EVENT_LOG', $eventLogPath)
        [Environment]::SetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE', $pnpTokenPath)
        [Environment]::SetEnvironmentVariable('AZURE_CLIENT_ID', 'client-id')
        [Environment]::SetEnvironmentVariable('AZURE_TENANT_ID', 'tenant-id')
        [Environment]::SetEnvironmentVariable('AZURE_AUTHORITY_HOST', 'https://login.microsoftonline.com/')
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @()
    sharepointpnp = @{
        sets = @(@{ name = 'core'; path = 'sharepoint/core' })
    }
    hooks = @{ preExport = 'hooks/pre-export.ps1' }
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
'@
        Mock Get-Module { [pscustomobject]@{ Version = [version]'3.4.0' } } -ParameterFilter { $Name -eq 'PnP.PowerShell' }
        Mock Connect-PnPOnline {}
        Mock Get-PnPSiteTemplate {
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'pnpExport'
        }

        Push-Location $script:exportSource
        try {
            & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main
        }
        finally {
            Pop-Location
            foreach ($name in $pnpEnvironmentNames) {
                [Environment]::SetEnvironmentVariable($name, $previousPnpEnvironment[$name])
            }
        }

        (Get-Content -LiteralPath $eventLogPath) -join ',' | Should -Be 'preExport,pnpExport'
        Should -Invoke Get-PnPSiteTemplate -Times 1 -Exactly
    }

    It 'runs Dataverse-independent hooks and SharePoint PnP export without connecting to Dataverse' {
        $eventLogPath = Join-Path $TestDrive 'pnp-export-independent-events.txt'
        $sourceHooks = Join-Path $script:exportSource 'hooks'
        New-Item -ItemType Directory -Path $sourceHooks, (Join-Path $script:exportSource 'sharepoint/core') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $sourceHooks 'pre.ps1') -Value "param(`$Context); Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'preExport'"
        Set-Content -LiteralPath (Join-Path $sourceHooks 'marked.ps1') -Value "param(`$Context); Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'marked'"
        Set-Content -LiteralPath (Join-Path $sourceHooks 'post.ps1') -Value "param(`$Context); Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'postExport'"
        Set-Content -LiteralPath (Join-Path $script:exportSource 'sharepoint/core/site.xml') -Value '<pnp:ProvisioningTemplate />'
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    requiresDataverse = $false
    cmrApps = @()
    sharepointpnp = @{
        sets = @(@{ name = 'core'; path = 'sharepoint/core' })
    }
    hooks = @{
        preExport = @('hooks/pre.ps1', @{ path = 'hooks/marked.ps1'; skipWhenDataverseDisabled = $true })
        postExport = @('hooks/post.ps1')
    }
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
'@
        $pnpTokenPath = Join-Path $TestDrive 'pnp-federated-token-independent'
        Set-Content -LiteralPath $pnpTokenPath -Value 'test-token'
        $pnpEnvironmentNames = @(
            'SHAREPOINT_SITE_URL'
            'ALM4DATAVERSE_TEST_EVENT_LOG'
            'AZURE_FEDERATED_TOKEN_FILE'
            'AZURE_CLIENT_ID'
            'AZURE_TENANT_ID'
            'AZURE_AUTHORITY_HOST'
            'ACTIONS_ID_TOKEN_REQUEST_URL'
            'ACTIONS_ID_TOKEN_REQUEST_TOKEN'
            'SYSTEM_OIDCREQUESTURI'
            'SYSTEM_ACCESSTOKEN'
            'AZURESUBSCRIPTION_SERVICE_CONNECTION_ID'
            'AZURESUBSCRIPTION_CLIENT_ID'
            'AZURESUBSCRIPTION_TENANT_ID'
        )
        $previousPnpEnvironment = @{}
        foreach ($name in $pnpEnvironmentNames) {
            $previousPnpEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', 'https://contoso.sharepoint.com/sites/core')
        [Environment]::SetEnvironmentVariable('ALM4DATAVERSE_TEST_EVENT_LOG', $eventLogPath)
        [Environment]::SetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE', $pnpTokenPath)
        [Environment]::SetEnvironmentVariable('AZURE_CLIENT_ID', 'client-id')
        [Environment]::SetEnvironmentVariable('AZURE_TENANT_ID', 'tenant-id')
        [Environment]::SetEnvironmentVariable('AZURE_AUTHORITY_HOST', 'https://login.microsoftonline.com/')
        Mock Get-Module { [pscustomobject]@{ Version = [version]'3.4.0' } } -ParameterFilter { $Name -eq 'PnP.PowerShell' }
        Mock Connect-PnPOnline {}
        Mock Get-PnPSiteTemplate {
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'pnpExport'
        }
        Push-Location $script:exportSource
        try {
            & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main
        }
        finally {
            Pop-Location
            foreach ($name in $pnpEnvironmentNames) {
                [Environment]::SetEnvironmentVariable($name, $previousPnpEnvironment[$name])
            }
        }

        @(Get-Content -LiteralPath $eventLogPath) | Should -Be @('preExport', 'pnpExport', 'postExport')
        Should -Invoke Get-DataverseConnection -Times 0 -Exactly
        Should -Invoke Get-PnPSiteTemplate -Times 1 -Exactly
    }

    It 'increments revision for additive changes and minor version for removals' -ForEach @(
        @{ Additive = $true; ExpectedVersion = '1.2.3.5' }
        @{ Additive = $false; ExpectedVersion = '1.3.3.0' }
    ) {
        New-Item -ItemType Directory -Path (Join-Path $script:exportSource 'solutions/Example') -Force | Out-Null
        Mock Compare-DataverseSolutionComponents { $Additive }
        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main
        Should -Invoke Set-DataverseSolution -Times 1 -Exactly -ParameterFilter { $Version -eq $ExpectedVersion }
        Should -Invoke Compare-DataverseSolutionComponents -Times 1 -Exactly
        @(Get-ChildItem $script:exportTemp).Count | Should -Be 0
        [xml]$xml = Get-Content (Join-Path $script:exportSource 'solutions/Example/Other/Solution.xml') -Raw
        $xml.ImportExportXml.SolutionManifest.Version | Should -Be $ExpectedVersion
    }

    It 'resets the solution counters to the branch base when Major.Build does not match' -ForEach @(
        @{ Additive = $true; ExpectedVersion = '1.0.3.1' }
        @{ Additive = $false; ExpectedVersion = '1.1.3.0' }
    ) {
        New-Item -ItemType Directory -Path (Join-Path $script:exportSource 'solutions/Example') -Force | Out-Null
        Mock Export-DataverseSolution {
            New-Item -ItemType Directory -Path (Join-Path $OutFolder 'Other') -Force | Out-Null
            Set-Content (Join-Path $OutFolder 'Other/Solution.xml') -Value '<ImportExportXml><SolutionManifest><Version>1.2.2.4</Version></SolutionManifest></ImportExportXml>'
        }
        Mock Compare-DataverseSolutionComponents { $Additive }
        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main
        Should -Invoke Set-DataverseSolution -Times 1 -Exactly -ParameterFilter { $Version -eq $ExpectedVersion }
        [xml]$xml = Get-Content (Join-Path $script:exportSource 'solutions/Example/Other/Solution.xml') -Raw
        $xml.ImportExportXml.SolutionManifest.Version | Should -Be $ExpectedVersion
    }

    It 'resets the solution counters when Major differs from the branch base' {
        New-Item -ItemType Directory -Path (Join-Path $script:exportSource 'solutions/Example') -Force | Out-Null
        Mock Export-DataverseSolution {
            New-Item -ItemType Directory -Path (Join-Path $OutFolder 'Other') -Force | Out-Null
            Set-Content (Join-Path $OutFolder 'Other/Solution.xml') -Value '<ImportExportXml><SolutionManifest><Version>2.2.3.4</Version></SolutionManifest></ImportExportXml>'
        }
        Mock Compare-DataverseSolutionComponents { $true }
        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main
        Should -Invoke Set-DataverseSolution -Times 1 -Exactly -ParameterFilter { $Version -eq '1.0.3.1' }
    }

    It 'uses checked increments when a solution version component is at its limit' -ForEach @(
        @{ CurrentVersion = '1.2.3.2147483647'; Additive = $true; Message = '*Cannot increment solution revision beyond*' }
        @{ CurrentVersion = '1.2147483647.3.0'; Additive = $false; Message = '*Cannot increment solution minor beyond*' }
    ) {
        New-Item -ItemType Directory -Path (Join-Path $script:exportSource 'solutions/Example') -Force | Out-Null
        Mock Export-DataverseSolution {
            New-Item -ItemType Directory -Path (Join-Path $OutFolder 'Other') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $OutFolder 'Other/Solution.xml') -Value "<ImportExportXml><SolutionManifest><Version>$CurrentVersion</Version></SolutionManifest></ImportExportXml>"
        }
        Mock Compare-DataverseSolutionComponents { $Additive }

        { & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main } |
            Should -Throw $Message
        Should -Invoke Set-DataverseSolution -Times 0 -Exactly
    }

    It 'leaves unchanged solution versions alone' {
        Mock git { $global:LASTEXITCODE = 0; '' }
        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main
        Should -Invoke Set-DataverseSolution -Times 0 -Exactly
        Should -Invoke Register-AlmSolutionVersion -Times 0 -Exactly
        [xml]$xml = Get-Content (Join-Path $script:exportSource 'solutions/Example/Other/Solution.xml') -Raw
        $xml.ImportExportXml.SolutionManifest.Version | Should -Be '1.2.3.4'
    }

    It 'fails loudly when git status exits unsuccessfully instead of treating output as unchanged' {
        Mock git { $global:LASTEXITCODE = 1; Write-Error 'fatal: unable to read repository metadata' -ErrorAction Continue }
        { & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main } |
            Should -Throw "*git status exited with code 1*fatal: unable to read repository metadata*"
        Should -Invoke Set-DataverseSolution -Times 0 -Exactly
        Should -Invoke Register-AlmSolutionVersion -Times 0 -Exactly
    }

    It 'does not treat git status stderr warnings as source changes when exit code is zero' {
        Mock git { $global:LASTEXITCODE = 0; Write-Error 'warning: ignored by porcelain output' -ErrorAction Continue }
        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main
        Should -Invoke Set-DataverseSolution -Times 0 -Exactly
        Should -Invoke Register-AlmSolutionVersion -Times 0 -Exactly
        [xml]$xml = Get-Content (Join-Path $script:exportSource 'solutions/Example/Other/Solution.xml') -Raw
        $xml.ImportExportXml.SolutionManifest.Version | Should -Be '1.2.3.4'
    }

    It 'fails explicitly when git status does not report an integer exit code' -ForEach @(
        @{ ExitCode = $null; Label = 'null' }
        @{ ExitCode = '0'; Label = 'string' }
    ) {
        Mock git { $global:LASTEXITCODE = $ExitCode; ' M solutions/Example/Other/Solution.xml' }
        { & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main } |
            Should -Throw "*git status did not report an integer exit code*"
        Should -Invoke Set-DataverseSolution -Times 0 -Exactly
    }

    It 'removes the synthesized default temp directory after a successful export' {
        $capturePath = Join-Path $TestDrive "export-temp-path-$([guid]::NewGuid().ToString('N')).txt"
        $existedPath = Join-Path $TestDrive "export-temp-existed-$([guid]::NewGuid().ToString('N')).txt"
        $hookDirectory = Join-Path $script:exportSource 'hooks'
        New-Item -ItemType Directory -Path $hookDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $hookDirectory 'capture-temp.ps1') -Value @"
param(`$Context)
Set-Content -LiteralPath '$capturePath' -Value `$Context.TempDirectory
Set-Content -LiteralPath '$existedPath' -Value (Test-Path -LiteralPath `$Context.TempDirectory -PathType Container)
"@
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @"
@{
    solutions = @(@{ name = 'Example' })
    hooks = @{ preExport = 'hooks/capture-temp.ps1' }
    export = @{ parallel = `$false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
"@
        $capturedTempDirectory = $null
        try {
            Push-Location $script:exportSource
            try {
                & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -BranchName main -DefaultBranchName main
            }
            finally {
                Pop-Location
                if (Test-Path -LiteralPath $capturePath) {
                    $capturedTempDirectory = (Get-Content -LiteralPath $capturePath -Raw).Trim()
                }
            }
            $capturedTempDirectory | Should -Not -BeNullOrEmpty
            (Get-Content -LiteralPath $existedPath -Raw).Trim() | Should -Be 'True'
            $capturedTempDirectory | Should -Match 'alm4dataverse-export-'
            Test-Path -LiteralPath $capturedTempDirectory | Should -BeFalse
        }
        finally {
            if ($capturedTempDirectory -and (Test-Path -LiteralPath $capturedTempDirectory)) {
                Remove-Item -LiteralPath $capturedTempDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    It 'removes the synthesized default temp directory when export fails' {
        $capturePath = Join-Path $TestDrive "export-temp-failure-path-$([guid]::NewGuid().ToString('N')).txt"
        $hookDirectory = Join-Path $script:exportSource 'hooks'
        New-Item -ItemType Directory -Path $hookDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $hookDirectory 'capture-temp.ps1') -Value @"
param(`$Context)
Set-Content -LiteralPath '$capturePath' -Value `$Context.TempDirectory
"@
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @"
@{
    solutions = @(@{ name = 'Example' })
    hooks = @{ preExport = 'hooks/capture-temp.ps1' }
    export = @{ parallel = `$false }
    buildVersion = @{ default = '1.3'; branches = @{} }
}
"@
        Mock Export-DataverseSolution { throw 'Export unavailable' }
        $capturedTempDirectory = $null
        try {
            Push-Location $script:exportSource
            try {
                { & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -BranchName main -DefaultBranchName main } | Should -Throw '*Export unavailable*'
            }
            finally {
                Pop-Location
                if (Test-Path -LiteralPath $capturePath) {
                    $capturedTempDirectory = (Get-Content -LiteralPath $capturePath -Raw).Trim()
                }
            }
            $capturedTempDirectory | Should -Not -BeNullOrEmpty
            $capturedTempDirectory | Should -Match 'alm4dataverse-export-'
            Test-Path -LiteralPath $capturedTempDirectory | Should -BeFalse
        }
        finally {
            if ($capturedTempDirectory -and (Test-Path -LiteralPath $capturedTempDirectory)) {
                Remove-Item -LiteralPath $capturedTempDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    It 'propagates export failure without updating environment versions' {
        Mock Export-DataverseSolution { throw 'Export unavailable' }
        { & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName main -DefaultBranchName main } | Should -Throw '*Export unavailable*'
        Should -Invoke Set-DataverseSolution -Times 0 -Exactly
    }

    It 'warns when a non-default branch uses the default version rule' {
        $oldGithubActions = $env:GITHUB_ACTIONS
        $oldTfBuild = $env:TF_BUILD
        try {
            $env:GITHUB_ACTIONS = $null
            $env:TF_BUILD = $null
            $null = & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName 'feature/new' -DefaultBranchName main 3>&1 |
                ForEach-Object { if ($_ -is [System.Management.Automation.WarningRecord]) { $script:capturedWarnings += $_.Message } }
        }
        finally {
            $env:GITHUB_ACTIONS = $oldGithubActions
            $env:TF_BUILD = $oldTfBuild
        }
        ($script:capturedWarnings -join "`n") | Should -Match "non-default branch 'feature/new'.*Configure buildVersion.branches"
    }

    It 'does not warn when a non-default branch has an explicit version rule' {
        Set-Content (Join-Path $script:exportSource 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }); hooks = @{}; export = @{ parallel = `$false }; buildVersion = @{ default = '1.3'; branches = @{ 'feature/new' = '2.0' } } }"
        $null = & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -BranchName 'feature/new' -DefaultBranchName main 3>&1 |
            ForEach-Object { if ($_ -is [System.Management.Automation.WarningRecord]) { $script:capturedWarnings += $_.Message } }
        $script:capturedWarnings.Count | Should -Be 0
    }
    It 'honors explicit data job dependencies when parallel execution is disabled' {
        $orderPath = Join-Path $TestDrive 'data-order.log'
        $savedOrderPath = $env:ALM4DATAVERSE_TEST_DATA_ORDER
        $env:ALM4DATAVERSE_TEST_DATA_ORDER = $orderPath
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    hooks = @{}
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
    dataJobs = @{ maxParallel = 1 }
    data = @(
        @{ tableName = 'contoso_a'; path = 'data/a'; dependsOn = @() }
        @{ tableName = 'contoso_c'; path = 'data/c'; dependsOn = @() }
        @{ tableName = 'contoso_b'; path = 'data/b'; dependsOn = @('contoso_a', 'contoso_c') }
    )
}
'@
        Mock Get-DataverseRecord {
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_DATA_ORDER -Value $TableName
            [pscustomobject]@{ Id = [guid]::NewGuid() }
        }
        Mock Set-DataverseRecordsFolder { }

        try {
            & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -EnvironmentName TEST -BranchName main -DefaultBranchName main
            (Get-Content -LiteralPath $orderPath) -join ',' | Should -Be 'contoso_a,contoso_c,contoso_b'
        }
        finally {
            $env:ALM4DATAVERSE_TEST_DATA_ORDER = $savedOrderPath
        }
    }

    It 'normalizes data dependencies and ignores deployment-only anchors when exporting' {
        $orderPath = Join-Path $TestDrive 'data-qualified-order.log'
        $savedOrderPath = $env:ALM4DATAVERSE_TEST_DATA_ORDER
        $env:ALM4DATAVERSE_TEST_DATA_ORDER = $orderPath
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    hooks = @{}
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
    dataJobs = @{ maxParallel = 1 }
    data = @(
        @{ name = 'second'; tableName = 'contoso_second'; path = 'data/second'; dependsOn = @('data:*') }
        @{ name = 'first'; tableName = 'contoso_first'; path = 'data/first'; dependsOn = @('phase:postImport') }
    )
}
'@
        Mock Get-DataverseRecord {
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_DATA_ORDER -Value $TableName
            [pscustomobject]@{ Id = [guid]::NewGuid() }
        }
        Mock Set-DataverseRecordsFolder { }

        try {
            & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -EnvironmentName TEST -BranchName main -DefaultBranchName main
            (Get-Content -LiteralPath $orderPath) -join ',' | Should -Be 'contoso_first,contoso_second'
        }
        finally {
            $env:ALM4DATAVERSE_TEST_DATA_ORDER = $savedOrderPath
        }
    }

    It 'exports declarative data with cmdlet options, FetchXML and deletion markers' {
        Set-Content -LiteralPath (Join-Path $script:exportSource 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    hooks = @{}
    export = @{ parallel = $false }
    buildVersion = @{ default = '1.3'; branches = @{} }
    data = @(
        @{
            tableName    = 'contoso_setting'
            path         = 'data/settings'
            columns      = @('contoso_name', 'contoso_value')
            filterValues = @(@{ 'contoso_name:Like' = 'App.%' })
            activeOnly   = $true
            idProperties = @('contoso_name')
        }
        @{
            path     = 'data/queues'
            onDelete = 'none'
            fetchXml = '<fetch><entity name="queue"><attribute name="queueid" /></entity></fetch>'
        }
    )
}
'@
        Mock Get-DataverseRecord { [pscustomobject]@{ Id = [guid]::NewGuid() } }
        Mock Set-DataverseRecordsFolder { }

        & $script:exportScript -SourceDirectory $script:exportSource -ArtifactStagingDirectory $script:exportArtifacts -TempDirectory $script:exportTemp -EnvironmentName TEST -BranchName main -DefaultBranchName main

        Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'contoso_setting' -and $null -eq $FetchXml -and $ActiveOnly -and
            ($Columns -join ',') -eq 'contoso_name,contoso_value' -and
            $FilterValues[0]['contoso_name:Like'] -eq 'App.%'
        }
        Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $null -eq $TableName -and $FetchXml -like '*<entity name="queue">*'
        }
        Should -Invoke Set-DataverseRecordsFolder -Times 1 -Exactly -ParameterFilter {
            ($OutputPath -replace '\\', '/') -like '*data/settings' -and $withdeletions -and
            ($idproperties -join ',') -eq 'contoso_name'
        }
        Should -Invoke Set-DataverseRecordsFolder -Times 1 -Exactly -ParameterFilter {
            ($OutputPath -replace '\\', '/') -like '*data/queues' -and -not $withdeletions
        }
    }
}

Describe 'Export temp directory default' {
    It 'resolves to a unique existing directory under the OS temp path without creating temp files' {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:exportScript, [ref]$tokens, [ref]$parseErrors)
        @($parseErrors).Count | Should -Be 0
        $parameter = @($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'TempDirectory' }) | Select-Object -First 1
        $parameter | Should -Not -BeNullOrEmpty
        $defaultText = $parameter.DefaultValue.Extent.Text
        $defaultText | Should -Not -Match 'GetTempFileName'
        $defaultBlock = [scriptblock]::Create($defaultText)
        $directories = [System.Collections.Generic.List[string]]::new()
        try {
            $first = [string]($defaultBlock.Invoke()[0])
            $directories.Add($first)
            $second = [string]($defaultBlock.Invoke()[0])
            $directories.Add($second)
            $first | Should -Not -Be $second
            $separators = [char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
            $tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd($separators)
            foreach ($directory in $directories) {
                $fullDirectory = [System.IO.Path]::GetFullPath($directory)
                [System.IO.Path]::GetDirectoryName($fullDirectory).TrimEnd($separators) | Should -Be $tempRoot
                $fullDirectory | Should -Match 'alm4dataverse-export-'
                Test-Path -LiteralPath $fullDirectory -PathType Container | Should -BeTrue
                @(Get-ChildItem -LiteralPath $fullDirectory -Force).Count | Should -Be 0
            }
        }
        finally {
            foreach ($directory in $directories) {
                if ($directory -and (Test-Path -LiteralPath $directory)) { Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue }
            }
        }
    }
}
