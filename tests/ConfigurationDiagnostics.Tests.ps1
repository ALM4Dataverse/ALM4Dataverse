BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/configuration-diagnostics.ps1')

    function Initialize-DiagnosticTestRepository {
        param(
            [Parameter(Mandatory)][string]$Root,
            [switch]$IncludeProvidedPlugin
        )

        $solutionPath = Join-Path $Root 'solutions/Example'
        New-Item -ItemType Directory -Path $solutionPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solutionPath 'customizations.xml') -Value @'
<ImportExportXml>
  <CanvasApps>
    <CanvasApp>
      <Name>contoso_portal</Name>
      <DisplayName>Customer Portal</DisplayName>
      <CanvasAppType>4</CanvasAppType>
    </CanvasApp>
    <CanvasApp>
      <Name>contoso_canvas</Name>
      <DisplayName>Regular Canvas App</DisplayName>
      <CanvasAppType>0</CanvasAppType>
    </CanvasApp>
  </CanvasApps>
  <WebResources>
    <WebResource>
      <Name>contoso_/portal/main.js</Name>
      <DisplayName>Portal bundle</DisplayName>
      <WebResourceType>3</WebResourceType>
    </WebResource>
    <WebResource>
      <Name>contoso_/portal/icon.png</Name>
      <WebResourceType>5</WebResourceType>
    </WebResource>
  </WebResources>
  <PluginAssemblies>
    <PluginAssembly>
      <Name>Contoso.Plugins</Name>
    </PluginAssembly>
  </PluginAssemblies>
</ImportExportXml>
'@
        if ($IncludeProvidedPlugin) {
            $pluginPath = Join-Path $solutionPath 'PluginAssemblies'
            New-Item -ItemType Directory -Path $pluginPath -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $pluginPath 'Contoso.Plugins.dll') -Value 'plugin'
        }
    }
}

Describe 'Shared configuration diagnostics facts' {
    It 'reads unambiguous components from checked-in solution files' {
        $root = Join-Path $TestDrive 'facts'
        Initialize-DiagnosticTestRepository -Root $root

        $candidates = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $root -SolutionEntries @(@{ name = 'Example' }))

        @($candidates | ForEach-Object Kind | Sort-Object -Unique) | Should -Be @('Code App', 'Plug-in assembly', 'Web resource bundle')
        $codeApp = $candidates | Where-Object Kind -eq 'Code App'
        $codeApp.DisplayName | Should -Be 'Customer Portal'
        $codeApp.MatchTokens | Should -Contain 'contoso_portal'
        $web = $candidates | Where-Object Kind -eq 'Web resource bundle'
        $web.MatchTokens | Should -Contain 'contoso_/portal'
        $web.DisplayName | Should -Match '1 resource'
        $plugin = $candidates | Where-Object Kind -eq 'Plug-in assembly'
        $plugin.ProvidedInSolution | Should -BeFalse
    }

    It 'does not classify a regular canvas app or non-code web resource as a component' {
        $root = Join-Path $TestDrive 'ignored'
        Initialize-DiagnosticTestRepository -Root $root
        $customizationsPath = Join-Path $root 'solutions/Example/customizations.xml'
        $content = Get-Content -LiteralPath $customizationsPath -Raw
        $content = $content -replace '<CanvasAppType>4</CanvasAppType>', '<CanvasAppType>0</CanvasAppType>'
        Set-Content -LiteralPath $customizationsPath -Value $content

        $candidates = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $root -SolutionEntries @(@{ name = 'Example' }))

        @($candidates | Where-Object Kind -eq 'Code App').Count | Should -Be 0
        $web = $candidates | Where-Object Kind -eq 'Web resource bundle'
        $web.MatchTokens | Should -Not -Contain 'contoso_/portal/icon.png'
    }

    It 'reads Code Apps and plug-in assemblies from the exported component-file layout' {
        $root = Join-Path $TestDrive 'exported-layout'
        $solution = Join-Path $root 'solutions/Example'
        $canvasPath = Join-Path $solution 'CanvasApps'
        $pluginPath = Join-Path $solution 'PluginAssemblies/Contoso.Plugins-1234'
        New-Item -ItemType Directory -Path (Join-Path $solution 'Other'), $canvasPath, $pluginPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solution 'Other/Customizations.xml') -Value '<ImportExportXml><CanvasApps /></ImportExportXml>'
        Set-Content -LiteralPath (Join-Path $canvasPath 'contoso_portal.meta.xml') -Value @'
<CanvasApp>
  <Name>contoso_portal</Name>
  <DisplayName>Customer Portal</DisplayName>
  <CanvasAppType>4</CanvasAppType>
</CanvasApp>
'@
        Set-Content -LiteralPath (Join-Path $pluginPath 'Contoso.Plugins.dll.data.xml') -Value @'
<PluginAssembly FullName="Contoso.Plugins, Version=1.0.0.0, Culture=neutral, PublicKeyToken=0123456789abcdef">
  <FileName>/PluginAssemblies/Contoso.Plugins-1234/Contoso.Plugins.dll</FileName>
</PluginAssembly>
'@
        Set-Content -LiteralPath (Join-Path $pluginPath 'Contoso.Plugins.dll') -Value 'assembly'

        $candidates = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $root -SolutionEntries @(@{ name = 'Example' }))

        $candidates.Count | Should -Be 2
        ($candidates | Where-Object Kind -eq 'Code App').DisplayName | Should -Be 'Customer Portal'
        $plugin = $candidates | Where-Object Kind -eq 'Plug-in assembly'
        $plugin.Name | Should -Be 'Contoso.Plugins'
        $plugin.ProvidedInSolution | Should -BeTrue

        $findings = @(Get-AlmConfigurationDiagnostic `
                -Configuration @{ solutions = @(@{ name = 'Example'; codeApps = @() }) } `
                -RepositoryRoot $root `
                -Facts @{ ComponentCandidates = $candidates; ApplicationConfiguration = @{}; SharedDefaults = @{} })
        @($findings | Where-Object Code -eq 'ALM-WARN-001').Count | Should -Be 1
        ($findings | Where-Object Code -eq 'ALM-WARN-001').ComponentKind | Should -Be 'Code App'
    }

    It 'marks a plugin already present in the solution as provided' {
        $root = Join-Path $TestDrive 'provided'
        Initialize-DiagnosticTestRepository -Root $root -IncludeProvidedPlugin

        $plugin = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $root -SolutionEntries @(@{ name = 'Example' })) |
            Where-Object Kind -eq 'Plug-in assembly'

        $plugin.ProvidedInSolution | Should -BeTrue
    }

    It 'treats missing or malformed solution XML as unavailable evidence' {
        $root = Join-Path $TestDrive 'malformed'
        $solutionPath = Join-Path $root 'solutions/Example'
        New-Item -ItemType Directory -Path $solutionPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solutionPath 'customizations.xml') -Value '<ImportExportXml><CanvasApps>'

        @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $root -SolutionEntries @(@{ name = 'Example' })).Count | Should -Be 0
        @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $root -SolutionEntries @(@{ name = 'Missing' })).Count | Should -Be 0
    }

    It 'marks a single web resource already present as provided and resolves live solution names' {
        $root = Join-Path $TestDrive 'single-web-resource'
        $solutionPath = Join-Path $root 'solutions/Example'
        New-Item -ItemType Directory -Path (Join-Path $solutionPath 'WebResources') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solutionPath 'customizations.xml') -Value @'
<ImportExportXml>
  <WebResources>
    <WebResource>
      <Name>main.js</Name>
      <WebResourceType>3</WebResourceType>
    </WebResource>
  </WebResources>
</ImportExportXml>
'@
        Set-Content -LiteralPath (Join-Path $solutionPath 'WebResources/main.js') -Value 'script'
        $candidates = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $root -SolutionEntries @([pscustomobject]@{ uniquename = 'Example'; friendlyname = 'Example' }))
        $candidates.Count | Should -Be 1
        $candidates[0].ProvidedInSolution | Should -BeTrue

        $status = @(Get-AlmComponentMappingStatus -Candidates $candidates -SolutionEntries @([pscustomobject]@{ uniquename = 'Example' }) -RepositoryRoot $root)
        $status[0].IsMapped | Should -BeTrue
        $status[0].ProvidedInSolution | Should -BeTrue
    }

    It 'merges live and file candidates by solution, kind and identity' {
        $live = [pscustomobject]@{
            SolutionName = 'Example'
            Kind         = 'Code App'
            Name         = 'contoso_portal'
            DisplayName  = 'Customer Portal'
            MatchTokens  = @('Customer Portal')
            Source       = 'Dataverse'
        }
        $file = [pscustomobject]@{
            SolutionName       = 'Example'
            Kind               = 'Code App'
            Name               = 'contoso_portal'
            DisplayName        = 'Customer Portal'
            MatchTokens        = @('contoso_portal')
            Source             = 'SolutionFile'
            ProvidedInSolution = $false
        }
        $other = [pscustomobject]@{
            SolutionName = 'Example'
            Kind         = 'Plug-in assembly'
            Name         = 'Contoso.Plugins'
            DisplayName  = 'Contoso.Plugins'
            MatchTokens  = @('Contoso.Plugins')
            Source       = 'SolutionFile'
        }

        $merged = @(Merge-AlmSolutionComponentCandidate -Candidates @($live, $file, $other))

        $merged.Count | Should -Be 2
        $codeApp = $merged | Where-Object Kind -eq 'Code App'
        $codeApp.MatchTokens | Should -Contain 'Customer Portal'
        $codeApp.MatchTokens | Should -Contain 'contoso_portal'
        $codeApp.Source | Should -Be 'Dataverse'
    }
}

Describe 'Shared configuration diagnostic rules' {
    It 'emits one warning per unmapped component and none for a matched Code App' {
        $root = Join-Path $TestDrive 'unmapped'
        Initialize-DiagnosticTestRepository -Root $root
        $configuration = @{ solutions = @(@{ name = 'Example'; mappings = @(); codeApps = @() }) }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root

        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)

        $findings.Count | Should -Be 3
        $codeAppFinding = $findings | Where-Object ComponentKind -eq 'Code App'
        $codeAppFinding.Code | Should -Be 'ALM-WARN-001'
        $codeAppFinding.DocumentationUrl | Should -Match 'warnings/alm-warn-001-unmapped-solution-component\.md$'
        $codeAppFinding.Message | Should -Match "Code App 'Customer Portal'"
        $codeAppFinding.Fix | Should -Match 'codeApps'

        $appPath = Join-Path $root 'code-apps/portal'
        New-Item -ItemType Directory -Path $appPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $appPath 'power.config.json') -Value '{"appDisplayName":"Customer Portal"}'
        $matchedConfiguration = @{ solutions = @(@{ name = 'Example'; codeApps = @('code-apps/portal'); mappings = @() }) }
        $matched = @(Get-AlmConfigurationDiagnostic -Configuration $matchedConfiguration -RepositoryRoot $root -Facts $facts)

        @($matched | Where-Object ComponentKind -eq 'Code App').Count | Should -Be 0
    }

    It 'suppresses a component already provided inside the solution' {
        $root = Join-Path $TestDrive 'provided-warning'
        Initialize-DiagnosticTestRepository -Root $root -IncludeProvidedPlugin
        $configuration = @{ solutions = @(@{ name = 'Example'; mappings = @(); codeApps = @() }) }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root

        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)

        @($findings | Where-Object ComponentKind -eq 'Plug-in assembly').Count | Should -Be 0
    }

    It 'warns about unsupported settings and unknown hook stages' {
        $root = Join-Path $TestDrive 'unsupported'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $application = @{ solutions = @(); unknownSetting = 'keep'; hooks = @{ preBuild = @(); madeUpStage = @() } }
        $findings = @(Get-AlmConfigurationDiagnostic `
                -Configuration @{ _main = $application; _defaults = @{} } `
                -RepositoryRoot $root `
                -Facts @{ ComponentCandidates = @(); ApplicationConfiguration = $application; SharedDefaults = @{} }) |
            Where-Object Code -eq 'ALM-WARN-002'

        $findings.Count | Should -Be 2
        $findings[0].Message | Should -Match "unknownSetting"
        $findings[1].Message | Should -Match "hooks\.madeUpStage"
        $findings[0].DocumentationUrl | Should -Match 'warnings/alm-warn-002-unsupported-configuration-setting\.md$'
    }

    It 'reports a warning when neither source pins Node.js' {
        $root = Join-Path $TestDrive 'node-missing'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $application = @{ solutions = @(); scriptDependencies = @{}; nugetDependencies = @{} }
        $findings = @(Get-AlmConfigurationDiagnostic `
                -Configuration $application `
                -RepositoryRoot $root `
                -Facts @{ ComponentCandidates = @(); ApplicationConfiguration = $application; SharedDefaults = @{ pacCliVersion = '2.16.1'; nodeVersion = '' }; HookStages = @(Get-AlmConfigurationHookStageName) }) |
            Where-Object Code -eq 'ALM-WARN-003' | Where-Object ComponentName -eq 'nodeVersion'

        $findings.Count | Should -Be 1
        $findings[0].Message | Should -Match 'BUILD and IMPORT fail.*Code Apps'
    }

    It 'validates suppression entries with the documented IDs, scopes and justifications' {
        $configuration = @{
            solutions = @()
            warningSuppressions = @(
                @{ id = 'alm-warn-001'; reason = 'Normalized case and global scope.' }
                @{ id = 'ALM-WARN-999'; reason = 'Unknown ID.' }
                @{ id = 'ALM-WARN-002'; scope = 'solutions/Example/Child'; reason = 'Bad scope.' }
                @{ id = 'ALM-WARN-003'; reason = '   ' }
                'not-a-hashtable'
            )
        }

        $suppressions = @(Get-AlmWarningSuppression -Configuration $configuration)
        $suppressions.Count | Should -Be 1
        $suppressions[0].Id | Should -Be 'ALM-WARN-001'
        $suppressions[0].Scope | Should -Be 'global'

        $issues = @(Get-AlmWarningSuppressionIssue -Configuration $configuration)
        $issues.Count | Should -Be 4
        @($issues | Where-Object Severity -eq 'warning').Count | Should -Be 4
        ($issues.Path -join ' ') | Should -Match 'warningSuppressions\[1\]'
        @(Get-AlmWarningSuppressionIssue -Configuration @{ warningSuppressions = 'invalid' })[0].Severity | Should -Be 'error'
    }

    It 'warns about runtime dependency overrides and missing shared defaults' {
        $root = Join-Path $TestDrive 'dependencies'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $application = @{
            solutions = @()
            pacCliVersion = '2.16.2'
            scriptDependencies = @{ ContosoModule = '1.2.3'; FloatingModule = '' }
            nugetDependencies = @{ 'Contoso.Library' = '1.0.0' }
        }
        $defaults = @{
            pacCliVersion = '2.16.1'
            nodeVersion = '26'
            scriptDependencies = @{ FloatingModule = '2.0.0'; ContosoModule = '1.0.0' }
            nugetDependencies = @{ 'Contoso.Library' = '1.0.0' }
        }
        $findings = @(Get-AlmConfigurationDiagnostic `
                -Configuration @{ _main = $application; _defaults = $defaults } `
                -RepositoryRoot $root `
                -Facts @{ ComponentCandidates = @(); ApplicationConfiguration = $application; SharedDefaults = $defaults }) |
            Where-Object Code -eq 'ALM-WARN-003'

        @($findings | Where-Object Message -Match 'PAC CLI is overridden').Count | Should -Be 1
        @($findings | Where-Object Message -Match 'ContosoModule.*overrides').Count | Should -Be 1
        @($findings | Where-Object Message -Match 'FloatingModule.*floating').Count | Should -Be 1
        $findings[0].DocumentationUrl | Should -Match 'warnings/alm-warn-003-runtime-dependency-advisory\.md$'
    }

    It 'suppresses matching warnings only when a justification is present' {
        $root = Join-Path $TestDrive 'suppression'
        Initialize-DiagnosticTestRepository -Root $root
        $application = @{
            solutions = @(@{ name = 'Example'; mappings = @(); codeApps = @() })
            warningSuppressions = @(
                @{ id = 'ALM-WARN-001'; scope = 'solutions/Example'; reason = 'Tracked in a separate project.' }
                @{ id = 'ALM-WARN-002'; scope = 'global'; reason = '' }
            )
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $application -RepositoryRoot $root

        $active = @(Get-AlmConfigurationDiagnostic -Configuration $application -RepositoryRoot $root -Facts $facts)
        $all = @(Get-AlmConfigurationDiagnostic -Configuration $application -RepositoryRoot $root -Facts $facts -IncludeSuppressed)

        @($active | Where-Object Code -eq 'ALM-WARN-001').Count | Should -Be 0
        $suppressed = @($all | Where-Object { $_.Code -eq 'ALM-WARN-001' -and $_.Suppressed })
        $suppressed.Count | Should -Be 3
        $suppressed[0].SuppressionReason | Should -Be 'Tracked in a separate project.'
        $suppressed[0].SuppressionScope | Should -Be 'solutions/Example'
        @(Get-AlmWarningSuppression -Configuration $application).Count | Should -Be 1
    }

    It 'does not apply a solution-scoped suppression to configuration warnings' {
        $root = Join-Path $TestDrive 'scoped'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $application = @{
            solutions = @()
            unknownSetting = 'keep'
            warningSuppressions = @(@{ id = 'ALM-WARN-002'; scope = 'solutions/Example'; reason = 'Scoped only.' })
        }
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $application -RepositoryRoot $root -Facts @{ ComponentCandidates = @(); ApplicationConfiguration = $application; SharedDefaults = @{} })

        @($findings | Where-Object Code -eq 'ALM-WARN-002').Count | Should -Be 1
    }

    It 'assigns every rule a unique ID and its own documentation page' {
        $rules = @(Get-AlmConfigurationDiagnosticRuleDefinition)
        $indexPath = Join-Path $script:repoRoot 'docs/config/configuration-warnings.md'
        $index = Get-Content -LiteralPath $indexPath -Raw

        $rules.Count | Should -BeGreaterThan 0
        @($rules.Code | Group-Object | Where-Object Count -gt 1).Count | Should -Be 0
        foreach ($rule in $rules) {
            $rule.Code | Should -Match '^ALM-WARN-\d{3}$'
            $url = Get-AlmConfigurationWarningDocumentationUrl -Code $rule.Code
            $url | Should -Match '/docs/config/warnings/alm-warn-\d{3}-[a-z0-9-]+\.md$'
            $relativePath = ($url -split '/docs/config/', 2)[1]
            $pagePath = Join-Path $script:repoRoot (Join-Path 'docs/config' $relativePath)
            Test-Path -LiteralPath $pagePath -PathType Leaf | Should -BeTrue
            $page = Get-Content -LiteralPath $pagePath -Raw
            $page | Should -Match ("(?m)^# " + [regex]::Escape($rule.Code) + ": " + [regex]::Escape($rule.Title) + "\r?$")
            $index | Should -Match ([regex]::Escape('(' + $relativePath + ')'))
        }
    }

    It 'reports an unassessed rule when its required fact source is unavailable' {
        $root = Join-Path $TestDrive 'unassessed'
        New-Item -ItemType Directory -Path $root -Force | Out-Null

        $result = @(Get-AlmConfigurationDiagnosticResult -Configuration @{ solutions = @() } -RepositoryRoot $root -Facts @{})
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration @{ solutions = @() } -RepositoryRoot $root -Facts @{})

        $mappingResult = $result | Where-Object Code -eq 'ALM-WARN-001'
        $mappingResult.Status | Should -Be 'NotAssessed'
        $mappingResult.Reason | Should -Match 'ComponentCandidates'
        ($result | Where-Object Code -eq 'ALM-WARN-003').Status | Should -Be 'NotAssessed'
        $findings.Count | Should -Be 0
    }
}
