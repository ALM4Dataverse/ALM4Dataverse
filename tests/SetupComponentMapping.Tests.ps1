BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    function Get-DataverseRecord {
        param($Connection, $TableName, $FilterValues, $Columns, $Top)
        $null = @($Connection, $TableName, $FilterValues, $Columns, $Top)
        throw 'Unexpected live read.'
    }
}

Describe 'Component mapping discovery and repository browser' {
    BeforeEach {
        $script:componentMenuChoices = [System.Collections.Generic.Queue[object]]::new()
        Mock Select-FromMenu {
            if ($script:componentMenuChoices.Count -eq 0) {
                throw "Unexpected component menu: $Title"
            }
            $choice = $script:componentMenuChoices.Dequeue()
            if ($null -eq $choice) { return $null }
            if ($choice -is [int]) { return $choice }
            $matchingIndices = @(
                for ($index = 0; $index -lt @($Items).Count; $index++) {
                    if ([string]$Items[$index] -like "$choice*") { $index }
                }
            )
            if ($matchingIndices.Count -ne 1) { throw "Menu option '$choice' matched $($matchingIndices.Count) items in '$Title'." }
            return $matchingIndices[0]
        }
        Mock Read-TextWithDefault { return $DefaultValue }
        Mock Read-YesNo { return $false }
        Mock Wait-ForUserAcknowledgement {}
    }

    It 'discovers selected solutions connection references and environment variable requirements' {
        $script:runtimeValueDataverseCalls = [System.Collections.Generic.List[object]]::new()
        Mock Get-DataverseRecord {
            $script:runtimeValueDataverseCalls.Add([pscustomobject]@{
                    TableName = $TableName
                    FilterValues = $FilterValues
                    Columns = $Columns
                })
            switch ($TableName) {
                'solutioncomponent' {
                    if ($FilterValues.solutionid -eq 'solution-one') {
                        return @(
                            [pscustomobject]@{ componenttype = 371; objectid = 'connection-id' }
                            [pscustomobject]@{ componenttype = 380; objectid = 'secret-definition-id' }
                            [pscustomobject]@{ componenttype = 380; objectid = 'default-definition-id' }
                            [pscustomobject]@{ componenttype = 381; objectid = 'value-id' }
                        )
                    }
                    return @(
                        [pscustomobject]@{ componenttype = 371; objectid = 'connection-id' }
                        [pscustomobject]@{ componenttype = 380; objectid = 'secret-definition-id' }
                    )
                }
                'connectionreference' {
                    return [pscustomobject]@{
                        connectionreferenceid = 'connection-id'
                        connectionreferencelogicalname = 'contoso_sharedsharepointonline'
                        connectionreferencedisplayname = 'SharePoint'
                    }
                }
                'environmentvariabledefinition' {
                    if ($FilterValues.environmentvariabledefinitionid -eq 'secret-definition-id') {
                        return [pscustomobject]@{
                            environmentvariabledefinitionid = 'secret-definition-id'
                            schemaname = 'contoso_APIKey'
                            displayname = 'API key'
                            defaultvalue = ''
                            type = 100000005
                        }
                    }
                    return [pscustomobject]@{
                        environmentvariabledefinitionid = 'default-definition-id'
                        schemaname = 'contoso_APIEndpoint'
                        displayname = 'API endpoint'
                        defaultvalue = 'https://api.example.invalid'
                        type = 100000000
                        isrequired = 1
                        hint = 'https://api.example.invalid'
                        learnmoreurl = 'https://example.invalid/runbook'
                        inputcontrolconfig = '{"inputcontroltype":"textbox","validation":{"regex":"^https://","maxlength":100}}'
                    }
                }
            }
        }

        $requirements = @(Get-SetupDataverseRuntimeValueRequirement `
                -Connection ([pscustomobject]@{ Url = 'https://dev.example.invalid' }) `
                -SolutionRecords @(
                    [pscustomobject]@{ solutionid = 'solution-one' }
                    [pscustomobject]@{ solutionid = 'solution-two' }
                ))

        $requirements.Count | Should -Be 3
        $connectionReference = $requirements | Where-Object RuntimeName -eq 'DataverseConnRef_contoso_sharedsharepointonline'
        $connectionReference.DisplayName | Should -Be 'SharePoint'
        $connectionReference.IsSensitive | Should -BeFalse
        $connectionReference.HasDefaultValue | Should -BeFalse
        $secretVariable = $requirements | Where-Object RuntimeName -eq 'DataverseEnvVar_contoso_APIKey'
        $secretVariable.DisplayName | Should -Be 'API key'
        $secretVariable.IsSensitive | Should -BeTrue
        $secretVariable.HasDefaultValue | Should -BeFalse
        $defaultVariable = $requirements | Where-Object RuntimeName -eq 'DataverseEnvVar_contoso_APIEndpoint'
        $defaultVariable.IsSensitive | Should -BeFalse
        $defaultVariable.HasDefaultValue | Should -BeTrue
        $defaultVariable.IsRequired | Should -BeTrue
        $defaultVariable.Hint | Should -Be 'https://api.example.invalid'
        $defaultVariable.LearnMoreUrl | Should -Be 'https://example.invalid/runbook'
        $defaultVariable.InputControlType | Should -Be 'textbox'
        $defaultVariable.DefinitionMetadata.HasValidationRules | Should -BeTrue
        $definitionCall = $script:runtimeValueDataverseCalls | Where-Object { $_.TableName -eq 'environmentvariabledefinition' } | Select-Object -First 1
        $definitionCall.Columns | Should -Contain 'inputcontrolconfig'
        @($script:runtimeValueDataverseCalls.TableName) | Should -Not -Contain 'environmentvariablevalue'
        Should -Invoke Get-DataverseRecord -Times 2 -Exactly -ParameterFilter {
            $TableName -eq 'connectionreference' -and
            $Columns -contains 'connectionreferencedisplayname'
        }
    }

    It 'normalizes repository-relative paths and rejects traversal' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'plugins') -Force | Out-Null

        Get-SetupComponentRelativePath -RepositoryRoot $root -Path 'plugins/Example' | Should -Be 'plugins/Example'
        Get-SetupComponentRelativePath -RepositoryRoot $root -Path '' | Should -Be ''
        { Get-SetupComponentRelativePath -RepositoryRoot $root -Path '../outside' } | Should -Throw '*must remain inside*'
        { Get-SetupComponentRelativePath -RepositoryRoot $root -Path '.git/config' } | Should -Throw '*Git metadata*'
        { Get-SetupComponentRelativePath -RepositoryRoot $root -Path 'plugins/.GIT/hooks' } | Should -Throw '*Git metadata*'
    }

    It 'builds breadcrumb segments from the repository root' {
        $rootCrumbs = @(Get-SetupRepositoryBreadcrumb -RelativePath '')
        $rootCrumbs.Count | Should -Be 1
        $rootCrumbs[0].Label | Should -Be 'Repository root'
        $rootCrumbs[0].Path | Should -Be ''

        $crumbs = @(Get-SetupRepositoryBreadcrumb -RelativePath 'webresources/core')
        @($crumbs.Label) | Should -Be @('Repository root', 'webresources', 'core')
        @($crumbs.Path) | Should -Be @('', 'webresources', 'webresources/core')
    }

    It 'adds the first mapping and Code App without a null array entry' {
        $solution = @{ name = 'Contoso' }

        Add-SetupComponentMappingToSolution -Solution $solution -Mapping @{ type = 'Folder'; source = 'web'; destination = 'WebResources/web' }
        Add-SetupCodeAppToSolution -Solution $solution -Path 'code-apps/portal'

        $solution.mappings.Count | Should -Be 1
        $solution.mappings[0].source | Should -Be 'web'
        $solution.codeApps.Count | Should -Be 1
        $solution.codeApps[0] | Should -Be 'code-apps/portal'
    }

    It 'builds a strict-mode safe input signature without solution data' {
        Set-StrictMode -Version Latest
        try {
            Get-SetupComponentMappingInputSignature -SolutionData $null | Should -Be ''
            Get-SetupComponentMappingInputSignature -SolutionData ([pscustomobject]@{
                    Solutions = @([pscustomobject]@{ name = 'Core' }, [pscustomobject]@{ name = 'Contoso' })
                }) | Should -Be 'Core;Contoso'
            Get-SetupComponentMappingInputSignature -SolutionData ([pscustomobject]@{ Solutions = @(@{ name = 'Core' }) }) | Should -Be 'Core'
        }
        finally {
            Set-StrictMode -Off
        }
    }

    It 'shows the configured Code App project path as the mapping source' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $script:componentMappingBlocks = [System.Collections.Generic.List[object]]::new()
        Mock Get-SetupWebHost { [pscustomobject]@{ Server = $null } }
        Mock Add-SetupWebContentBlock { $script:componentMappingBlocks.Add($Block) }
        $candidate = [pscustomobject]@{
            SolutionName = 'Contoso'
            DisplayName  = 'Portal'
            Kind         = 'Code App'
            Destination  = 'CanvasApps/contoso_portal'
        }

        Show-SetupComponentMappingTable -Statuses @([pscustomobject]@{ Candidate = $candidate; IsMapped = $true; Mapping = 'code-apps/portal' })

        $script:componentMappingBlocks.Count | Should -Be 1
        $row = $script:componentMappingBlocks[0].rows[0]
        $row[3] | Should -Be 'Mapped'
        $row[4] | Should -Be 'code-apps/portal'
        $row[5] | Should -Be 'CanvasApps/contoso_portal'
    }

    It 'lists project markers and refreshes newly added files from disk' {
        $root = Join-Path $TestDrive 'repo'
        $project = Join-Path $root 'code-apps/portal'
        New-Item -ItemType Directory -Path $project -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $project 'power.config.json') -Value '{"appDisplayName":"Portal"}'
        Set-Content -LiteralPath (Join-Path $project 'package.json') -Value '{}'

        $entries = @(Get-SetupRepositoryPathEntry -RepositoryRoot $root -RelativePath 'code-apps')
        $entries[0].Name | Should -Be 'portal'
        $entries[0].Markers | Should -Contain 'Code App'
        $entries[0].Markers | Should -Contain 'npm'

        Set-Content -LiteralPath (Join-Path $project 'portal.csproj') -Value '<Project />'
        @(Get-SetupRepositoryPathEntry -RepositoryRoot $root -RelativePath 'code-apps/portal').Name | Should -Contain 'portal.csproj'
    }

    It 'fast-forwards a clean local repository during remote refresh' {
        $remote = Join-Path $TestDrive 'remote.git'
        $working = Join-Path $TestDrive 'working'
        & git init --bare --quiet $remote
        & git clone --quiet $remote $working
        & git -C $working config user.email test@example.invalid
        & git -C $working config user.name 'Setup Test'
        Set-Content -LiteralPath (Join-Path $working 'README.md') -Value 'one'
        & git -C $working add README.md
        & git -C $working commit --quiet -m initial
        & git -C $working push --quiet -u origin HEAD:main
        & git --git-dir=$remote symbolic-ref HEAD refs/heads/main

        $second = Join-Path $TestDrive 'second'
        & git clone --quiet --branch main $remote $second
        & git -C $second checkout --quiet -B main
        & git -C $second config user.email test@example.invalid
        & git -C $second config user.name 'Setup Test'
        Set-Content -LiteralPath (Join-Path $second 'new.txt') -Value 'two'
        & git -C $second add new.txt
        & git -C $second commit --quiet -m update
        & git -C $second push --quiet origin main

        Sync-SetupRepositoryWorkingTreeFromRemote -RepositoryRoot $working -Branch main
        Test-Path -LiteralPath (Join-Path $working 'new.txt') | Should -BeTrue
    }

    It 'does not overwrite local repository changes during remote refresh' {
        $root = Join-Path $TestDrive 'repo'
        & git init --quiet $root
        & git -C $root config user.email test@example.invalid
        & git -C $root config user.name 'Setup Test'
        Set-Content -LiteralPath (Join-Path $root 'README.md') -Value 'local'
        & git -C $root add README.md
        & git -C $root commit --quiet -m initial
        Set-Content -LiteralPath (Join-Path $root 'README.md') -Value 'changed'

        { Sync-SetupRepositoryWorkingTreeFromRemote -RepositoryRoot $root -Branch main } | Should -Throw '*local changes*'
    }

    It 'navigates a folder browser and returns the selected folder' {
        $root = Join-Path $TestDrive 'repo'
        $portal = Join-Path $root 'code-apps/portal'
        New-Item -ItemType Directory -Path $portal -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $portal 'power.config.json') -Value '{}'
        $script:componentMenuChoices.Enqueue('Open folder: portal')
        $script:componentMenuChoices.Enqueue('Use this folder: code-apps/portal')

        Select-SetupRepositoryPath -RepositoryRoot $root -InitialRelativePath 'code-apps' -Title 'Browse project' -RepositoryBranch '' | Should -Be 'code-apps/portal'
    }

    It 'rescans the current folder after disk refresh' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'plugins') -Force | Out-Null
        $script:folderScanCount = 0
        Mock Get-SetupRepositoryPathEntry {
            $script:folderScanCount++
            if ($script:folderScanCount -eq 1) { return @([pscustomobject]@{ Name='plugins'; RelativePath='plugins'; IsDirectory=$true; Markers=@() }) }
            return @()
        }
        $script:componentMenuChoices.Enqueue('Refresh folder list from disk')
        $script:componentMenuChoices.Enqueue('Use this folder: plugins')

        Select-SetupRepositoryPath -RepositoryRoot $root -InitialRelativePath 'plugins' -Title 'Browse' -RepositoryBranch '' | Should -Be 'plugins'
        $script:folderScanCount | Should -Be 2
    }

    It 'offers remote refresh and returns to the browser after an error' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'plugins') -Force | Out-Null
        Mock Get-SetupRepositoryPathEntry { @() }
        Mock Sync-SetupRepositoryWorkingTreeFromRemote { throw 'remote rejected' }
        $script:componentMenuChoices.Enqueue("Fetch 'main' from remote and refresh")
        $script:componentMenuChoices.Enqueue('Back')
        Select-SetupRepositoryPath -RepositoryRoot $root -InitialRelativePath 'plugins' -Title 'Browse' | Should -BeNullOrEmpty
        Should -Invoke Sync-SetupRepositoryWorkingTreeFromRemote -Times 1 -Exactly -ParameterFilter { $RepositoryRoot -eq $root -and $Branch -eq 'main' }
    }

    It 'accepts a manual path and returns null on cancellation' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'plugins/Contoso') -Force | Out-Null
        $script:componentMenuChoices.Enqueue('Type a path')
        Mock Read-TextWithDefault { 'plugins/Contoso' }
        Select-SetupRepositoryPath -RepositoryRoot $root -Title 'Browse' | Should -Be 'plugins/Contoso'

        $script:componentMenuChoices.Enqueue('Back')
        Select-SetupRepositoryPath -RepositoryRoot $root -Title 'Browse' | Should -BeNullOrEmpty
    }

    It 'preserves configured source folders across publication cleanup' {
        $root = Join-Path $TestDrive 'repo'
        $source = Join-Path $root 'code-apps/portal'
        New-Item -ItemType Directory -Path $source -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $source 'power.config.json') -Value '{"appDisplayName":"Portal"}'
        $preserved = Save-SetupConfiguredSourcePath -RepositoryRoot $root -Solutions @(@{ codeApps = @('code-apps/portal') })
        Remove-Item -LiteralPath $source -Recurse -Force
        Restore-SetupConfiguredSourcePath -RepositoryRoot $root -PreservationRoot $preserved
        Test-Path -LiteralPath (Join-Path $source 'power.config.json') | Should -BeTrue
        Remove-SetupConfiguredSourcePreservation -PreservationRoot $preserved
    }
}

Describe 'Dataverse solution component candidates' {
    BeforeEach {
        $script:componentRecords = @(
            [pscustomobject]@{ componenttype = 10039; objectid = 'package-id' }
            [pscustomobject]@{ componenttype = 91; objectid = 'assembly-id' }
            [pscustomobject]@{ componenttype = 300; objectid = 'canvas-id' }
            [pscustomobject]@{ componenttype = 61; objectid = 'web-one' }
            [pscustomobject]@{ componenttype = 61; objectid = 'web-two' }
        )
        Mock Get-DataverseRecord {
            param($TableName, $FilterValues)
            switch ($TableName) {
                'solutioncomponent' { return $script:componentRecords }
                'pluginpackage' { return [pscustomobject]@{ pluginpackageid = 'package-id'; uniquename = 'Contoso.Plugins' } }
                'pluginassembly' { return [pscustomobject]@{ pluginassemblyid = 'assembly-id'; name = 'Contoso.Legacy'; packageid = $null } }
                'canvasapp' { return [pscustomobject]@{ canvasappid = 'canvas-id'; name = 'contoso_portal'; displayname = 'Customer Portal'; canvasapptype = 4 } }
                'webresource' {
                    if ($FilterValues.webresourceid -eq 'web-one') { return [pscustomobject]@{ webresourceid = 'web-one'; name = 'contoso_/portal/index.html'; displayname = 'Portal HTML'; webresourcetype = 1 } }
                    return [pscustomobject]@{ webresourceid = 'web-two'; name = 'contoso_/portal/app.js'; displayname = 'Portal JS'; webresourcetype = 3 }
                }
            }
        }
    }

    It 'discovers plugin packages, assemblies, Code Apps and grouped web resources' {
        $records = @([pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Contoso'; friendlyname = 'Contoso' })
        $candidates = @(Get-SetupSolutionComponentCandidate -Connection ([pscustomobject]@{}) -SolutionRecords $records)

        @($candidates | Where-Object Kind -eq 'Plug-in package').Count | Should -Be 1
        @($candidates | Where-Object Kind -eq 'Plug-in assembly').Count | Should -Be 1
        @($candidates | Where-Object Kind -eq 'Code App').Count | Should -Be 1
        $web = @($candidates | Where-Object Kind -eq 'Web resource bundle')
        $web.Count | Should -Be 1
        $web[0].Name | Should -Be 'contoso_/portal'
        $web[0].Destination | Should -Be 'WebResources\contoso_\portal'
    }

    It 'accepts plugin package component type records without requiring an assembly row' {
        $script:componentRecords = @([pscustomobject]@{ componenttype = 10039; objectid = 'package-id' })
        $records = @([pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Contoso'; friendlyname = 'Contoso' })
        $candidates = @(Get-SetupSolutionComponentCandidate -Connection ([pscustomobject]@{}) -SolutionRecords $records)

        $candidates.Count | Should -Be 1
        $candidates[0].Kind | Should -Be 'Plug-in package'
        $candidates[0].Destination | Should -Be 'pluginpackages\Contoso.Plugins\package\Contoso.Plugins.nupkg'
    }

    It 'ignores package-associated assemblies, unsupported canvas types and non-code web resources' {
        $script:componentRecords = @(
            [pscustomobject]@{ componenttype = 91; objectid = 'assembly-id' }
            [pscustomobject]@{ componenttype = 300; objectid = 'canvas-id' }
            [pscustomobject]@{ componenttype = 61; objectid = 'web-one' }
        )
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solutioncomponent' { return $script:componentRecords }
                'pluginassembly' { return [pscustomobject]@{ name = 'Packaged.Assembly'; packageid = 'package-id' } }
                'canvasapp' { return [pscustomobject]@{ name = 'canvas'; displayname = 'Regular canvas app'; canvasapptype = 0 } }
                'webresource' { return [pscustomobject]@{ name = 'contoso_/icon.png'; displayname = 'Icon'; webresourcetype = 5 } }
            }
        }
        $records = @([pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Contoso' })

        @(Get-SetupSolutionComponentCandidate -Connection ([pscustomobject]@{}) -SolutionRecords $records).Count | Should -Be 0
    }

    It 'discovers plug-in packages when the solution component feed is empty' {
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'solutioncomponent' { return @() }
                'pluginpackage' { return [pscustomobject]@{ pluginpackageid = 'package-id'; uniquename = 'Contoso.Plugins'; name = 'Contoso Plugins' } }
                default { return $null }
            }
        }
        $records = @([pscustomobject]@{ solutionid = 'solution-id'; uniquename = 'Contoso' })

        $candidates = @(Get-SetupSolutionComponentCandidate -Connection ([pscustomobject]@{}) -SolutionRecords $records)

        $candidates.Count | Should -Be 1
        $candidates[0].Kind | Should -Be 'Plug-in package'
        $candidates[0].Name | Should -Be 'Contoso.Plugins'
    }
}

Describe 'Component mapping status and configuration persistence' {
    It 'matches Code Apps by power.config.json display name and reports warnings' {
        $root = Join-Path $TestDrive 'repo'
        $appPath = Join-Path $root 'code-apps/portal'
        New-Item -ItemType Directory -Path $appPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $appPath 'power.config.json') -Value '{"appDisplayName":"Customer Portal"}'

        $solution = @{ name = 'Contoso'; codeApps = @('code-apps/portal'); mappings = @() }
        $candidate = [pscustomobject]@{
            Kind = 'Code App'; SolutionName = 'Contoso'; DisplayName = 'Customer Portal'; MatchTokens = @('Customer Portal')
        }
        $status = @(Get-SetupComponentMappingStatus -Candidates @($null, $candidate) -SolutionEntries @($solution) -RepositoryRoot $root)
        $status[0].IsMapped | Should -BeTrue
        Get-SetupComponentMappingSummary -SolutionData ([pscustomobject]@{ Solutions = @($solution) }) -Candidates @($candidate) -SolutionEntries @($solution) -RepositoryRoot $root | Should -Be '1 mapped component'

        $unmapped = @{ name = 'Contoso'; mappings = @(); codeApps = @() }
        $summary = Get-SetupComponentMappingSummary -SolutionData ([pscustomobject]@{ Solutions = @($unmapped) }) -Candidates @($candidate) -SolutionEntries @($unmapped) -RepositoryRoot $root
        $summary | Should -Match 'with no mapped source code'
        Get-SetupComponentMappingWarning -SolutionData ([pscustomobject]@{ Solutions = @($unmapped) }) -Candidates @($candidate) -SolutionEntries @($unmapped) -RepositoryRoot $root | Should -Match 'has no mapped source code'
        Get-SetupComponentMappingWarning `
            -SolutionData ([pscustomobject]@{ Solutions = @($unmapped) }) `
            -Candidates @($candidate) `
            -SolutionEntries @($unmapped) `
            -Suppressions @(@{ id = 'ALM-001'; scope = 'global'; reason = 'Tracked elsewhere.' }) `
            -RepositoryRoot $root | Should -Be ''

        $dataverseRecord = [pscustomobject]@{ uniquename = 'Contoso'; friendlyname = 'Contoso'; codeApps = @('code-apps/portal') }
        $dataverseStatus = @(Get-SetupComponentMappingStatus -Candidates @($candidate) -SolutionEntries @($dataverseRecord) -RepositoryRoot $root)
        $dataverseStatus[0].IsMapped | Should -BeTrue

        $provided = [pscustomobject]@{ Kind = 'Plug-in assembly'; SolutionName = 'Contoso'; DisplayName = 'Contoso.Plugins'; ProvidedInSolution = $true }
        $providedStatus = @(Get-SetupComponentMappingStatus -Candidates @($provided) -SolutionEntries @($unmapped) -RepositoryRoot $root)
        $providedStatus[0].IsMapped | Should -BeTrue
        $providedStatus[0].ProvidedInSolution | Should -BeTrue
        Get-SetupComponentMappingSummary -SolutionData ([pscustomobject]@{ Solutions = @($unmapped) }) -Candidates @($provided) -SolutionEntries @($unmapped) -RepositoryRoot $root | Should -Be '1 mapped component'
    }

    It 'uses checked-in solution files when no environment connection is available' {
        $root = Join-Path $TestDrive 'repo'
        $solutionPath = Join-Path $root 'solutions/Contoso'
        New-Item -ItemType Directory -Path $solutionPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solutionPath 'customizations.xml') -Value @'
<ImportExportXml>
  <CanvasApps>
    <CanvasApp>
      <Name>contoso_portal</Name>
      <DisplayName>Customer Portal</DisplayName>
      <CanvasAppType>4</CanvasAppType>
    </CanvasApp>
  </CanvasApps>
</ImportExportXml>
'@

        $candidates = @(Get-SetupSolutionComponentCandidateForRepository `
                -RepositoryRoot $root `
                -SolutionRecords @([pscustomobject]@{ uniquename = 'Contoso' }))

        $candidates.Count | Should -Be 1
        $candidates[0].Kind | Should -Be 'Code App'
        $candidates[0].DisplayName | Should -Be 'Customer Portal'
        @(Get-AlmConfigurationDiagnostic `
                -Configuration @{ solutions = @(@{ name = 'Contoso'; codeApps = @() }) } `
                -RepositoryRoot $root `
                -Facts @{ ComponentCandidates = $candidates })[0].Message | Should -Match "does not have source code mapped"
    }

    It 'lists unmapped JavaScript and HTML web resources as editable mapping candidates' {
        $root = Join-Path $TestDrive 'script-web-resource-candidates'
        $solutionPath = Join-Path $root 'solutions/Contoso'
        New-Item -ItemType Directory -Path (Join-Path $solutionPath 'WebResources/portal') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solutionPath 'WebResources/portal/main.js') -Value 'console.log(1);'
        Set-Content -LiteralPath (Join-Path $solutionPath 'WebResources/portal/index.html') -Value '<html />'
        $solutionRecord = [pscustomobject]@{ uniquename = 'Contoso' }
        $unmapped = @{ name = 'Contoso'; mappings = @() }

        $candidates = @(Get-SetupSolutionComponentCandidateForRepository -RepositoryRoot $root -SolutionRecords @($solutionRecord))
        @($candidates | Where-Object Kind -eq 'JavaScript web resource').Count | Should -Be 1
        @($candidates | Where-Object Kind -eq 'HTML web resource').Count | Should -Be 1
        $statuses = @(Get-SetupComponentMappingStatus -Candidates $candidates -SolutionEntries @($unmapped) -RepositoryRoot $root)
        $statuses.Count | Should -Be 2
        @($statuses | Where-Object { $_.IsMapped }).Count | Should -Be 0
        $setupData = [pscustomobject]@{ Solutions = @($unmapped) }
        Get-SetupComponentMappingSummary -SolutionData $setupData -Candidates $candidates -SolutionEntries @($unmapped) -RepositoryRoot $root | Should -Match '2 components with no mapped source code'
        $warning = Get-SetupComponentMappingWarning -SolutionData $setupData -Candidates $candidates -SolutionEntries @($unmapped) -RepositoryRoot $root
        $warning | Should -Match 'ALM-040'
        $warning | Should -Match 'ALM-041'
        Get-SetupComponentMappingWarning -SolutionData $setupData -Candidates $candidates -SolutionEntries @($unmapped) -Suppressions @(@{ id = 'ALM-040'; scope = 'global'; reason = 'Accepted.' }) -RepositoryRoot $root |
            Should -Not -Match 'ALM-040'

        $mapped = @{ name = 'Contoso'; mappings = @(@{ type = 'Folder'; source = 'webresources/portal'; destination = 'WebResources/portal' }) }
        $mappedStatuses = @(Get-SetupComponentMappingStatus -Candidates $candidates -SolutionEntries @($mapped) -RepositoryRoot $root)
        @($mappedStatuses | Where-Object { $_.IsMapped }).Count | Should -Be 2
        Get-SetupComponentMappingWarning -SolutionData ([pscustomobject]@{ Solutions = @($mapped) }) -Candidates $candidates -SolutionEntries @($mapped) -RepositoryRoot $root | Should -Be ''
    }

    It 'preserves existing mapping and Code App properties while refreshing solution selection' {
        $selected = @([pscustomobject]@{ uniquename = 'Contoso'; solutionid = 'id'; friendlyname = 'Contoso' })
        $existing = @(@{ name = 'Contoso'; mappings = @(@{ type = 'Folder'; source = 'webresources/portal'; destination = 'WebResources\portal' }); codeApps = @('code-apps/portal'); custom = 'keep' })
        $result = @(ConvertTo-SetupSolutionConfigEntry -SelectedSolutions $selected -ExistingSolutions $existing)
        $result[0].mappings[0].source | Should -Be 'webresources/portal'
        $result[0].codeApps | Should -Be 'code-apps/portal'
        $result[0].custom | Should -Be 'keep'
    }

    It 'writes edited mapping and Code App fields without dropping custom solution properties' {
        $configPath = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value @'
@{
    customRoot = 'keep'
    solutions = @(
        @{
            name = 'Contoso'
            customSolution = 'keep'
            mappings = @(@{ type = 'Folder'; source = 'old'; destination = 'WebResources\old' })
            codeApps = @('old-app')
        }
    )
}
'@
        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(@{
                name = 'Contoso'
                mappings = @(@{ type = 'Folder'; source = 'new'; destination = 'WebResources\new' })
                codeApps = @('new-app')
                codeAppPublishMethod = 'solution'
            }) | Should -BeTrue
        $config = Import-PowerShellDataFile -LiteralPath $configPath
        $config.customRoot | Should -Be 'keep'
        $config.solutions[0].customSolution | Should -Be 'keep'
        $config.solutions[0].mappings[0].source | Should -Be 'new'
        $config.solutions[0].codeApps | Should -Be 'new-app'
        $config.solutions[0].codeAppPublishMethod | Should -Be 'solution'
    }

    It 'matches plug-in and web-resource candidates against configured source or destination' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $solution = @{ name = 'Contoso'; mappings = @(@{ type = 'FileToFile'; source = 'plugins/Contoso.dll'; destination = 'PluginAssemblies/Contoso.dll' }) }
        $plugin = [pscustomobject]@{ Kind = 'Plug-in assembly'; SolutionName = 'Contoso'; MatchTokens = @('Contoso.dll') }
        $unrelated = [pscustomobject]@{ Kind = 'Web resource bundle'; SolutionName = 'Contoso'; MatchTokens = @('OtherBundle') }

        (Test-SetupComponentCandidateMapping -Candidate $plugin -Solution $solution -RepositoryRoot $root).IsMapped | Should -BeTrue
        (Test-SetupComponentCandidateMapping -Candidate $unrelated -Solution $solution -RepositoryRoot $root).IsMapped | Should -BeFalse

        $assembly = [pscustomobject]@{ Kind = 'Plug-in assembly'; SolutionName = 'Contoso'; MatchTokens = @('Contoso') }
        $stemMatch = @{ name = 'Contoso'; mappings = @(@{ type = 'FileToFile'; source = 'plugins/Contoso.dll'; destination = 'PluginAssemblies/Contoso.dll' }) }
        $stemOnly = @{ name = 'Contoso'; mappings = @(@{ type = 'FileToFile'; source = 'plugins/ContosoOther.dll'; destination = 'PluginAssemblies/ContosoOther.dll' }) }
        $bundle = [pscustomobject]@{ Kind = 'Web resource bundle'; SolutionName = 'Contoso'; MatchTokens = @('contoso_/portal') }
        $bundleMatch = @{ name = 'Contoso'; mappings = @(@{ type = 'Folder'; source = 'webresources/portals'; destination = 'WebResources/contoso_/portal' }) }
        $bundlePrefix = @{ name = 'Contoso'; mappings = @(@{ type = 'Folder'; source = 'webresources/portals'; destination = 'WebResources/contoso_/portalLegacy' }) }

        (Test-SetupComponentCandidateMapping -Candidate $assembly -Solution $stemMatch -RepositoryRoot $root).IsMapped | Should -BeTrue
        (Test-SetupComponentCandidateMapping -Candidate $assembly -Solution $stemOnly -RepositoryRoot $root).IsMapped | Should -BeFalse
        (Test-SetupComponentCandidateMapping -Candidate $bundle -Solution $bundleMatch -RepositoryRoot $root).IsMapped | Should -BeTrue
        (Test-SetupComponentCandidateMapping -Candidate $bundle -Solution $bundlePrefix -RepositoryRoot $root).IsMapped | Should -BeFalse
        @(Get-SetupComponentMappingStatus -Candidates @() -SolutionEntries @($solution) -RepositoryRoot $root).Count | Should -Be 0
    }

    It 'collects and snapshots configured relative source paths only' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'webresources/site') -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $root 'webresources/site/package.json') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'webresources/site/index.html') -Value '<html />'
        $solutions = @(@{
                mappings = @(
                    @{ type = 'Folder'; source = 'webresources/site'; destination = 'WebResources/site' }
                    @{ type = 'Folder'; source = '%GeneratedRoot%'; destination = 'Generated' }
                )
                codeApps = @('webresources/site')
            })
        @(Get-SetupConfiguredSourcePath -Solutions $solutions) | Should -Be @('webresources/site')
        $snapshot = Save-SetupConfiguredSourcePath -RepositoryRoot $root -Solutions $solutions
        Remove-Item -LiteralPath (Join-Path $root 'webresources/site') -Recurse -Force
        Restore-SetupConfiguredSourcePath -RepositoryRoot $root -PreservationRoot $snapshot
        Test-Path -LiteralPath (Join-Path $root 'webresources/site/index.html') | Should -BeTrue
        Remove-SetupConfiguredSourcePreservation -PreservationRoot $snapshot -Confirm:$false
    }

    It 'returns no source snapshot when there are no configured paths' {
        Save-SetupConfiguredSourcePath -RepositoryRoot $TestDrive -Solutions @(@{ name = 'Empty' }) | Should -BeNullOrEmpty
    }

    It 'writes uploaded files atomically and preserves them through publication cleanup' {
        $root = Join-Path $TestDrive 'upload-repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'config') -Force | Out-Null

        $written = Save-SetupRepositoryUploadedFile -RepositoryRoot $root -RelativePath 'config/empty.xml' -Content @()
        $written | Should -Be 'config/empty.xml'
        $uploadedFile = Join-Path $root 'config/empty.xml'
        Test-Path -LiteralPath $uploadedFile -PathType Leaf | Should -BeTrue
        (Get-Item -LiteralPath $uploadedFile).Length | Should -Be 0
        @(Get-SetupUploadedRepositoryFile -RepositoryRoot $root) | Should -Contain 'config/empty.xml'

        Set-Content -LiteralPath (Join-Path $root 'config/existing.xml') -Value '<entities />' -NoNewline
        { Save-SetupRepositoryUploadedFile -RepositoryRoot $root -RelativePath 'config/existing.xml' -Content ([byte[]]@(1, 2, 3)) } |
            Should -Throw '*already exists*'
        Get-Content -LiteralPath (Join-Path $root 'config/existing.xml') -Raw | Should -Be '<entities />'

        $snapshot = Save-SetupConfiguredSourcePath -RepositoryRoot $root
        Remove-Item -LiteralPath (Join-Path $root 'config') -Recurse -Force
        Restore-SetupConfiguredSourcePath -RepositoryRoot $root -PreservationRoot $snapshot
        Test-Path -LiteralPath $uploadedFile -PathType Leaf | Should -BeTrue
        Remove-SetupConfiguredSourcePreservation -PreservationRoot $snapshot -Confirm:$false
    }

    It 'rejects uploads ignored by git before publishing' {
        $root = Join-Path $TestDrive 'upload-ignored-repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'assets') -Force | Out-Null
        & git -C $root init --quiet 2>&1 | Out-Null
        Set-Content -LiteralPath (Join-Path $root '.gitignore') -Value '*.zip'

        { Save-SetupRepositoryUploadedFile -RepositoryRoot $root -RelativePath 'assets/package.zip' -Content ([byte[]]@(1, 2)) } |
            Should -Throw '*ignored by .gitignore*'
        Test-Path -LiteralPath (Join-Path $root 'assets/package.zip') | Should -BeFalse

        $written = Save-SetupRepositoryUploadedFile -RepositoryRoot $root -RelativePath 'assets/package.json' -Content ([byte[]]@(1, 2))
        $written | Should -Be 'assets/package.json'
        Set-Content -LiteralPath (Join-Path $root '.gitignore') -Value '*.json'
        { Save-SetupConfiguredSourcePath -RepositoryRoot $root } | Should -Throw '*ignored by .gitignore*'
    }

    It 'rechecks ignored uploads against the checked-out publication branch' {
        $root = Join-Path $TestDrive 'upload-branch-ignore-repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'assets') -Force | Out-Null
        & git -C $root init --quiet 2>&1 | Out-Null
        & git -C $root config user.name 'Fixture'
        & git -C $root config user.email 'fixture@example.invalid'
        $defaultBranch = (& git -C $root symbolic-ref --short HEAD).Trim()
        Set-Content -LiteralPath (Join-Path $root 'README.md') -Value 'fixture'
        & git -C $root add README.md
        & git -C $root commit --quiet -m 'Initial commit'
        & git -C $root branch release
        & git -C $root checkout --quiet release
        Set-Content -LiteralPath (Join-Path $root '.gitignore') -Value '*.zip'
        & git -C $root add .gitignore
        & git -C $root commit --quiet -m 'Ignore archives on release'
        & git -C $root checkout --quiet $defaultBranch

        Save-SetupRepositoryUploadedFile -RepositoryRoot $root -RelativePath 'assets/package.zip' -Content ([byte[]]@(1, 2)) |
            Should -Be 'assets/package.zip'
        $snapshot = Save-SetupConfiguredSourcePath -RepositoryRoot $root
        try {
            & git -C $root checkout --quiet release
            { Assert-SetupUploadedRepositoryFilesPublishable -RepositoryRoot $root } | Should -Throw '*ignored by .gitignore*'
        }
        finally {
            Remove-SetupConfiguredSourcePreservation -PreservationRoot $snapshot -Confirm:$false
        }
    }

    It 'rejects uploads through linked folders that leave the repository' {
        $root = Join-Path $TestDrive 'upload-link-repo'
        $outside = Join-Path $TestDrive 'upload-link-outside'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        New-Item -ItemType Directory -Path $outside -Force | Out-Null
        $link = Join-Path $root 'linked'
        try {
            if ($IsWindows) {
                $null = New-Item -ItemType Junction -Path $link -Target $outside -ErrorAction Stop
            }
            else {
                $null = New-Item -ItemType SymbolicLink -Path $link -Target $outside -ErrorAction Stop
            }
        }
        catch {
            Set-ItResult -Skipped -Because 'creating directory links is not supported on this runner'
            return
        }
        try {
            { Save-SetupRepositoryUploadedFile -RepositoryRoot $root -RelativePath 'linked/escaped.xml' -Content ([byte[]]@(1, 2, 3)) } |
                Should -Throw '*symbolic links or reparse points*'
            Test-Path -LiteralPath (Join-Path $outside 'escaped.xml') | Should -BeFalse
        }
        finally {
            Remove-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
        }
    }

    It 'never preserves configured source paths that escape the repository' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $outside = Join-Path $TestDrive 'outside'
        New-Item -ItemType Directory -Path $outside -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $outside 'secret.txt') -Value 'secret'
        $solutions = @(@{
                mappings = @(
                    @{ type = 'Folder'; source = '../outside'; destination = 'WebResources/outside' }
                    @{ type = 'Folder'; source = '.git/hooks'; destination = 'WebResources/hooks' }
                )
                codeApps = @('../outside', '.git')
            })

        $snapshot = Save-SetupConfiguredSourcePath -RepositoryRoot $root -Solutions $solutions -Verbose 4>$null

        @(Get-ChildItem -LiteralPath $snapshot -Recurse -File -Force).Count | Should -Be 0
        Remove-SetupConfiguredSourcePreservation -PreservationRoot $snapshot -Confirm:$false
    }
}

Describe 'Component mapping prompt flows' {
    BeforeEach {
        $script:componentMenuChoices = [System.Collections.Generic.Queue[object]]::new()
        $script:componentMappingTableCalls = 0
        Mock Select-FromMenu {
            if ($script:componentMenuChoices.Count -eq 0) { throw "Unexpected component menu: $Title" }
            $choice = $script:componentMenuChoices.Dequeue()
            if ($null -eq $choice) { return $null }
            if ($choice -is [int]) { return $choice }
            $matchingIndices = @(
                for ($index = 0; $index -lt @($Items).Count; $index++) {
                    if ([string]$Items[$index] -like "$choice*") { $index }
                }
            )
            if ($matchingIndices.Count -ne 1) { throw "Menu option '$choice' matched $($matchingIndices.Count) items in '$Title'." }
            return $matchingIndices[0]
        }
        Mock Read-TextWithDefault { return $DefaultValue }
        Mock Read-YesNo { return $false }
        Mock Wait-ForUserAcknowledgement {}
    }

    It 'browses, imports-later, manually selects, and skips a source path' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'plugins') -Force | Out-Null
        $script:componentMenuChoices.Enqueue('Browse files already in the repository')
        Mock Select-SetupRepositoryPath { 'plugins' }
        Read-SetupComponentSourcePath -RepositoryRoot $root -Title 'plugin' -RepositoryBranch '' | Should -Be 'plugins'

        $script:componentMenuChoices.Enqueue('I will add files to the repository now, then refresh')
        Mock Select-SetupRepositoryPath { 'plugins' }
        Read-SetupComponentSourcePath -RepositoryRoot $root -Title 'plugin' -RepositoryBranch '' | Should -Be 'plugins'
        Should -Invoke Wait-ForUserAcknowledgement -Times 1 -Exactly -ParameterFilter { $Message -like 'Add the files now*' }

        $script:componentMenuChoices.Enqueue('Enter a repository-relative path manually')
        Mock Read-TextWithDefault { 'plugins' }
        Read-SetupComponentSourcePath -RepositoryRoot $root -Title 'plugin' -RepositoryBranch '' | Should -Be 'plugins'

        $script:componentMenuChoices.Enqueue('Skip this mapping for now')
        Read-SetupComponentSourcePath -RepositoryRoot $root -Title 'plugin' -RepositoryBranch '' | Should -BeNullOrEmpty
    }

    It 'reports an invalid manual source path and leaves the mapping unconfigured' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null

        $script:componentMenuChoices.Enqueue('Enter a repository-relative path manually')
        Mock Read-TextWithDefault { '../outside' }
        Read-SetupComponentSourcePath -RepositoryRoot $root -Title 'plugin' -RepositoryBranch '' | Should -BeNullOrEmpty

        $script:componentMenuChoices.Enqueue('Enter a repository-relative path manually')
        Mock Read-TextWithDefault { 'missing/folder' }
        Read-SetupComponentSourcePath -RepositoryRoot $root -Title 'plugin' -RepositoryBranch '' | Should -BeNullOrEmpty
    }

    It 'accepts an absolute or %VARIABLE% mapping source without browsing' {
        $root = Join-Path $TestDrive 'repo-external'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $script:componentMenuChoices.Enqueue('Enter an absolute path or %VARIABLE% reference')
        Mock Read-TextWithDefault { '/build/output/Contoso.Plugin.dll' }
        Read-SetupComponentSourcePath -RepositoryRoot $root -Title 'plugin' -RepositoryBranch '' | Should -Be '/build/output/Contoso.Plugin.dll'

        $script:componentMenuChoices.Enqueue('Enter an absolute path or %VARIABLE% reference')
        Mock Read-TextWithDefault { '%BUILD_OUTPUT%/plugin.dll' }
        Read-SetupComponentSourcePath -RepositoryRoot $root -Title 'plugin' -RepositoryBranch '' | Should -Be '%BUILD_OUTPUT%/plugin.dll'
    }

    It 'keeps the parallel flag, display name and unknown build-command keys' {
        $script:buildYesNoAnswers = [System.Collections.Generic.Queue[bool]]::new()
        $script:buildYesNoAnswers.Enqueue($true)   # Configure a BUILD command
        $script:buildYesNoAnswers.Enqueue($false)  # Run in parallel
        Mock Read-YesNo { $script:buildYesNoAnswers.Dequeue() }
        Mock Read-TextWithDefault {
            switch -Wildcard ($Prompt) {
                'Build executable' { 'dotnet' }
                'Build arguments*' { 'build, Plugin.csproj' }
                'Build working directory' { 'plugins/example' }
                'Build command display name*' { 'Build plugin' }
            }
        }
        $existing = @{
            name             = 'Old name'
            executable       = 'dotnet'
            arguments        = @('build')
            workingDirectory = '.'
            parallel         = $true
            customSetting    = 'keep'
        }
        $command = Read-SetupComponentBuildCommand -ExistingCommand $existing -DefaultWorkingDirectory '.' -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $command.name | Should -Be 'Build plugin'
        $command.parallel | Should -BeFalse
        $command.customSetting | Should -Be 'keep'
    }

    It 'creates, updates, and declines a BUILD command' {
        Mock Read-YesNo { $false }
        Read-SetupComponentBuildCommand -DefaultWorkingDirectory 'plugins/example' -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable | Should -BeNullOrEmpty

        Mock Read-YesNo { $true }
        Mock Read-TextWithDefault {
            switch -Wildcard ($Prompt) {
                'Build executable' { 'dotnet' }
                'Build arguments*' { 'build, Plugin.csproj' }
                'Build working directory' { 'plugins/example' }
            }
        }
        $command = Read-SetupComponentBuildCommand -ExistingCommand @{ name = 'Build plugin' } -DefaultWorkingDirectory '.' -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $command.executable | Should -Be 'dotnet'
        $command.arguments | Should -Be @('build', 'Plugin.csproj')
        $command.workingDirectory | Should -Be 'plugins/example'
        $command.name | Should -Be 'Build plugin'
    }

    It 'creates and edits mappings with selected type, source, destination and build settings' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'webresources/site') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'webresources/site/package.json') -Value '{}'
        $script:componentMenuChoices.Enqueue(1)
        Mock Read-SetupComponentSourcePath { 'webresources/site' }
        Mock Read-TextWithDefault { 'WebResources/site' }
        Mock Read-YesNo { $false }
        $mapping = Read-SetupComponentMapping -RepositoryRoot $root -RepositoryBranch main -SolutionName Contoso -Candidate ([pscustomobject]@{ Kind='Web resource bundle'; DisplayName='Portal'; Destination='WebResources/portal' }) -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $mapping.type | Should -Be 'Folder'
        $mapping.source | Should -Be 'webresources/site'
        $mapping.destination | Should -Be 'WebResources/site'

        $script:componentMenuChoices.Enqueue(1)
        Mock Read-SetupComponentSourcePath { 'webresources/site' }
        Mock Read-TextWithDefault { 'WebResources/site' }
        Mock Read-YesNo { $true }
        Mock Read-SetupComponentBuildCommand { @{ executable='npm'; arguments=@('run','build') } }
        $updated = Read-SetupComponentMapping -RepositoryRoot $root -RepositoryBranch main -SolutionName Contoso -ExistingMapping @{ type='Folder'; source='webresources/old'; destination='WebResources/old' } -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $updated.buildCommand.executable | Should -Be 'npm'
    }

    It 'starts the source browser at the repository root when the default folder is absent' {
        $root = Join-Path $TestDrive 'repo-defaults'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $script:capturedInitialPaths = [System.Collections.Generic.List[string]]::new()
        Mock Read-SetupComponentSourcePath {
            $script:capturedInitialPaths.Add([string]$InitialRelativePath)
            return $null
        }
        $candidate = [pscustomobject]@{ Kind = 'Plug-in assembly'; DisplayName = 'Contoso'; Destination = 'PluginAssemblies/Contoso.dll' }

        $script:componentMenuChoices.Enqueue(0)
        Read-SetupComponentMapping -RepositoryRoot $root -RepositoryBranch main -SolutionName Contoso -Candidate $candidate -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable | Should -BeNullOrEmpty
        $script:capturedInitialPaths[0] | Should -Be ''

        New-Item -ItemType Directory -Path (Join-Path $root 'plugins') -Force | Out-Null
        $script:componentMenuChoices.Enqueue(0)
        Read-SetupComponentMapping -RepositoryRoot $root -RepositoryBranch main -SolutionName Contoso -Candidate $candidate -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable | Should -BeNullOrEmpty
        $script:capturedInitialPaths[1] | Should -Be 'plugins'
    }

    It 'rejects an empty mapping source and a folder selected for FileToFile' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'plugins/Sample') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'plugins/Sample/Sample.dll') -Value 'binary'

        $script:componentMenuChoices.Enqueue(1)
        Mock Read-SetupComponentSourcePath { '' }
        Read-SetupComponentMapping -RepositoryRoot $root -RepositoryBranch main -SolutionName Contoso -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable | Should -BeNullOrEmpty

        $script:componentMenuChoices.Enqueue(0)
        Mock Read-SetupComponentSourcePath { 'plugins/Sample' }
        Mock Read-TextWithDefault { 'PluginAssemblies/Sample.dll' }
        Read-SetupComponentMapping -RepositoryRoot $root -RepositoryBranch main -SolutionName Contoso -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable | Should -BeNullOrEmpty

        $script:componentMenuChoices.Enqueue(0)
        Mock Read-SetupComponentSourcePath { 'plugins/Sample/Sample.dll' }
        Mock Read-TextWithDefault { 'PluginAssemblies/Sample.dll' }
        $fileMapping = Read-SetupComponentMapping -RepositoryRoot $root -RepositoryBranch main -SolutionName Contoso -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $fileMapping.type | Should -Be 'FileToFile'
        $fileMapping.source | Should -Be 'plugins/Sample/Sample.dll'
    }

    It 'offers a BUILD command for a folder mapping without an npm project' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'plugins/Sample') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'plugins/Sample/Sample.csproj') -Value '<Project />'
        $script:componentMenuChoices.Enqueue(1)
        Mock Read-SetupComponentSourcePath { 'plugins/Sample' }
        Mock Read-TextWithDefault { 'PluginAssemblies/Sample' }
        Mock Read-YesNo { $true }
        Mock Read-SetupComponentBuildCommand { @{ executable = 'dotnet'; arguments = @('build') } }

        $mapping = Read-SetupComponentMapping -RepositoryRoot $root -RepositoryBranch main -SolutionName Contoso -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $mapping.type | Should -Be 'Folder'
        $mapping.buildCommand.executable | Should -Be 'dotnet'
    }

    It 'validates Code App project files and requires a lock file' {
        $root = Join-Path $TestDrive 'repo'
        $project = Join-Path $root 'code-apps/portal'
        New-Item -ItemType Directory -Path $project -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $project 'power.config.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $project 'package.json') -Value '{}'
        Mock Read-SetupComponentSourcePath { 'code-apps/portal' }
        { Read-SetupCodeAppPath -RepositoryRoot $root -RepositoryBranch main -Title 'Code App' -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable } | Should -Throw '*package-lock.json*'
        Set-Content -LiteralPath (Join-Path $project 'package-lock.json') -Value '{}'
        Read-SetupCodeAppPath -RepositoryRoot $root -RepositoryBranch main -Title 'Code App' -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable | Should -Be 'code-apps/portal'
    }
}

Describe 'Component mapping editor actions' {
    BeforeEach {
        $script:componentMenuChoices = [System.Collections.Generic.Queue[object]]::new()
        Mock Select-FromMenu {
            if ($script:componentMenuChoices.Count -eq 0) { throw "Unexpected component menu: $Title" }
            $choice = $script:componentMenuChoices.Dequeue()
            if ($null -eq $choice) { return $null }
            if ($choice -is [int]) { return $choice }
            $matchingIndices = @(
                for ($index = 0; $index -lt @($Items).Count; $index++) {
                    if ([string]$Items[$index] -like "$choice*") { $index }
                }
            )
            if ($matchingIndices.Count -ne 1) { throw "Menu option '$choice' matched $($matchingIndices.Count) items in '$Title'." }
            return $matchingIndices[0]
        }
        Mock Write-Section {}
        Mock Show-SetupComponentMappingTable { $script:componentMappingTableCalls++ }
        Mock Write-Host {}
        Mock Read-YesNo { $true }
    }

    It 'keeps mappings made in the session when the editor is closed with Back' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $script:componentMenuChoices.Enqueue('Add a Code App')
        $script:componentMenuChoices.Enqueue('Contoso')
        $script:componentMenuChoices.Enqueue('Patch the solution package before import')
        $script:componentMenuChoices.Enqueue($null)
        Mock Read-SetupCodeAppPath { 'code-apps/portal' }
        $solution = @{ name = 'Contoso'; mappings = @(); codeApps = @() }

        $result = Invoke-SetupComponentMappingEditor -SolutionEntries @($solution) -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $null -eq $result | Should -BeFalse
        $result.Changed | Should -BeTrue
        $result.SolutionEntries[0].codeApps | Should -Contain 'code-apps/portal'
    }

    It 'adds a custom mapping and a Code App, then refreshes discovery' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $script:componentMenuChoices.Enqueue('Add a custom plug-in or web resource mapping')
        $script:componentMenuChoices.Enqueue('Contoso')
        $script:componentMenuChoices.Enqueue('Add a Code App')
        $script:componentMenuChoices.Enqueue('Contoso')
        $script:componentMenuChoices.Enqueue('Patch the solution package before import')
        $script:componentMenuChoices.Enqueue('Refresh repository and solution components')
        $script:componentMenuChoices.Enqueue('Done')
        Mock Read-SetupComponentMapping { @{ type='Folder'; source='webresources/site'; destination='WebResources/site' } }
        Mock Read-SetupCodeAppPath { 'code-apps/portal' }
        $script:componentMappingRefreshCalls = 0
        $solution = @{ name='Contoso'; mappings=@(); codeApps=@() }
        $result = Invoke-SetupComponentMappingEditor -SolutionEntries @($solution) -RepositoryRoot $root -RefreshDiscovery { $script:componentMappingRefreshCalls++; [pscustomobject]@{ Candidates=@() } } -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $result.Changed | Should -BeTrue
        $result.SolutionEntries[0].mappings[0].source | Should -Be 'webresources/site'
        $result.SolutionEntries[0].codeApps | Should -Contain 'code-apps/portal'
        $script:componentMappingRefreshCalls | Should -Be 1
    }

    It 'edits and removes existing entries' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $solution = @{ name='Contoso'; mappings=@(@{type='Folder';source='old';destination='WebResources/old'}); codeApps=@('code-apps/old') }
        $script:componentMenuChoices.Enqueue('Mapping: old -> WebResources/old |')
        $script:componentMenuChoices.Enqueue('Edit component')
        $script:componentMenuChoices.Enqueue('Done')
        Mock Read-SetupComponentMapping { @{type='Folder';source='new';destination='WebResources/new'} }
        $edited = Invoke-SetupComponentMappingEditor -SolutionEntries @($solution) -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $edited.SolutionEntries[0].mappings[0].source | Should -Be 'new'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Manage component mappings' -and
            $Items -contains 'Mapping: old -> WebResources/old | Solution: Contoso | Status: Mapped' -and
            $MenuSections.Count -gt 1
        }
        $script:componentMappingTableCalls | Should -Be 0

        $script:componentMenuChoices.Enqueue('Code App: code-apps/old |')
        $script:componentMenuChoices.Enqueue('Remove component')
        $script:componentMenuChoices.Enqueue('Done')
        Mock Read-YesNo { $true }
        $removed = Invoke-SetupComponentMappingEditor -SolutionEntries @($solution) -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $removed.SolutionEntries[0].mappings.Count | Should -Be 1
        $removed.SolutionEntries[0].codeApps.Count | Should -Be 0

        $script:componentMenuChoices.Enqueue('Mapping: old -> WebResources/old |')
        $script:componentMenuChoices.Enqueue('Remove component')
        $script:componentMenuChoices.Enqueue('Done')
        $removedMapping = Invoke-SetupComponentMappingEditor -SolutionEntries $removed.SolutionEntries -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $removedMapping.SolutionEntries[0].mappings.Count | Should -Be 0
    }

    It 'exposes the publish method when editing a Code App' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $solution = @{ name = 'Contoso'; mappings = @(); codeApps = @('code-apps/old'); codeAppPublishMethod = 'solution' }
        $script:componentMenuChoices.Enqueue('Code App: code-apps/old |')
        $script:componentMenuChoices.Enqueue('Edit component')
        $script:componentMenuChoices.Enqueue('Use PAC code push after import')
        $script:componentMenuChoices.Enqueue('Done')
        Mock Read-SetupCodeAppPath { 'code-apps/old' }

        $edited = Invoke-SetupComponentMappingEditor -SolutionEntries @($solution) -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $edited.SolutionEntries[0].codeApps | Should -Contain 'code-apps/old'
        $edited.SolutionEntries[0].codeAppPublishMethod | Should -Be 'pac'
    }

    It 'creates mapping subitems with typed icons and add actions' {
        $solution = @{
            name      = 'Contoso'
            mappings  = @(@{ type = 'Folder'; source = 'webresources/site'; destination = 'WebResources/site' })
            codeApps  = @('code-apps/portal')
           codeSites = @('code-sites/portal')
        }

        $items = @(Get-SetupComponentMappingMenuItems -SolutionEntries @($solution))

        $items.Label | Should -Be @(
            'Mapping: webresources/site -> WebResources/site (Contoso)'
            'Code App: code-apps/portal (Contoso)'
            'Code Site: code-sites/portal (Contoso)'
            'Add a mapping'
            'Add a Code App'
            'Add a Code Site'
        )
        $items.Icon | Should -Be @('mapping', 'codeapp', 'codesite', 'plus', 'plus', 'plus')
        $items[0].Target.Kind | Should -Be 'Mapping'
        $items[1].Target.Kind | Should -Be 'Code App'
        $items[2].Target.Kind | Should -Be 'Code Site'
        $items[3].Target.Kind | Should -Be 'AddMapping'
        $items[5].Target.Kind | Should -Be 'AddCodeSite'
    }

    It 'starts an add mapping flow directly from a subitem' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $script:componentMenuChoices.Enqueue('Contoso')
        Mock Read-SetupComponentMapping { @{ type = 'Folder'; source = 'webresources/site'; destination = 'WebResources/site' } }
        $solution = @{ name = 'Contoso'; mappings = @(); codeApps = @() }

        $result = Invoke-SetupComponentMappingEditor `
            -SolutionEntries @($solution) `
            -RepositoryRoot $root `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef stable `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddMapping' })

        $result.Changed | Should -BeTrue
        $result.SolutionEntries[0].mappings[0].source | Should -Be 'webresources/site'
        $script:componentMenuChoices.Count | Should -Be 0
    }

    It 'edits a configured mapping directly from a subitem' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Mock Read-SetupComponentMapping { @{ type = 'Folder'; source = 'new'; destination = 'WebResources/new' } }
        $solution = @{ name = 'Contoso'; mappings = @(@{ type = 'Folder'; source = 'old'; destination = 'WebResources/old' }); codeApps = @() }

        $result = Invoke-SetupComponentMappingEditor `
            -SolutionEntries @($solution) `
            -RepositoryRoot $root `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef stable `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'Mapping'; SolutionName = 'Contoso'; ItemIndex = 0 })

        $result.Changed | Should -BeTrue
        $result.SolutionEntries[0].mappings[0].source | Should -Be 'new'
        $script:componentMenuChoices.Count | Should -Be 0
    }

    It 'keeps the editor usable when a Code App folder is invalid' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $solution = @{ name = 'Contoso'; mappings = @(); codeApps = @() }
        $script:componentMenuChoices.Enqueue('Add a Code App')
        $script:componentMenuChoices.Enqueue('Contoso')
        $script:componentMenuChoices.Enqueue('Done')
        Mock Read-SetupCodeAppPath { throw "Code App folder 'code-apps/x' must contain 'power.config.json'." }

        $result = Invoke-SetupComponentMappingEditor -SolutionEntries @($solution) -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $result.SolutionEntries[0].codeApps.Count | Should -Be 0
        $result.Changed | Should -BeFalse
    }
}
