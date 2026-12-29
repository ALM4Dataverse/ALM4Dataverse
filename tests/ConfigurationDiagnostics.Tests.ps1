BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/configuration-diagnostics.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/static-analysis.ps1')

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
        @($findings | Where-Object Code -eq 'ALM-001').Count | Should -Be 1
        ($findings | Where-Object Code -eq 'ALM-001').ComponentKind | Should -Be 'Code App'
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

    It 'keeps a script-only web-resource bundle when a live candidate is merged first' {
        $root = Join-Path $TestDrive 'script-only-merge'
        Initialize-DiagnosticTestRepository -Root $root
        $fileBundle = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $root -SolutionEntries @(@{ name = 'Example' })) |
            Where-Object Kind -eq 'Web resource bundle'
        $fileBundle.ScriptWebResourceOnly | Should -BeTrue

        $liveBundle = [pscustomobject]@{
            SolutionName = 'Example'
            Kind         = 'Web resource bundle'
            Name         = [string]$fileBundle.Name
            DisplayName  = 'Portal bundle (1 resource)'
            MatchTokens  = @('contoso_/portal/main.js')
            Source       = 'Dataverse'
        }
        $merged = @(Merge-AlmSolutionComponentCandidate -Candidates @($liveBundle, $fileBundle) |
                Where-Object Kind -eq 'Web resource bundle')

        $merged.Count | Should -Be 1
        $merged[0].ScriptWebResourceOnly | Should -BeTrue

        $configuration = @{ solutions = @(@{ name = 'Example'; mappings = @(); codeApps = @() }) }
        $facts = @{
            ComponentCandidates         = $merged
            ScriptWebResourceCandidates = @(Get-AlmSolutionScriptWebResourceCandidate -RepositoryRoot $root -SolutionEntries @(@{ name = 'Example' }))
        }
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)

        @($findings | Where-Object Code -eq 'ALM-001').Count | Should -Be 0
        @($findings | Where-Object Code -eq 'ALM-040').Count | Should -Be 1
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
        @($findings | Where-Object Code -eq 'ALM-001').Count | Should -Be 2
        @($findings | Where-Object { $_.Code -eq 'ALM-001' -and $_.ComponentKind -eq 'Web resource bundle' }).Count | Should -Be 0
        @($findings | Where-Object Code -eq 'ALM-040').Count | Should -Be 1
        $codeAppFinding = $findings | Where-Object ComponentKind -eq 'Code App'
        $codeAppFinding.Code | Should -Be 'ALM-001'
        $codeAppFinding.DocumentationUrl | Should -Match 'warnings/alm-001-unmapped-solution-component\.md$'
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
            Where-Object Code -eq 'ALM-002'

        $findings.Count | Should -Be 2
        $findings[0].Message | Should -Match "unknownSetting"
        $findings[1].Message | Should -Match "hooks\.madeUpStage"
        $findings[0].DocumentationUrl | Should -Match 'warnings/alm-002-unsupported-configuration-setting\.md$'
    }

    It 'reports a warning when neither source pins Node.js' {
        $root = Join-Path $TestDrive 'node-missing'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $application = @{ solutions = @(); scriptDependencies = @{}; nugetDependencies = @{} }
        $findings = @(Get-AlmConfigurationDiagnostic `
                -Configuration $application `
                -RepositoryRoot $root `
                -Facts @{ ComponentCandidates = @(); ApplicationConfiguration = $application; SharedDefaults = @{ pacCliVersion = '2.16.1'; nodeVersion = '' }; HookStages = @(Get-AlmConfigurationHookStageName) }) |
            Where-Object Code -eq 'ALM-003' | Where-Object ComponentName -eq 'nodeVersion'

        $findings.Count | Should -Be 1
        $findings[0].Message | Should -Match 'BUILD and IMPORT fail.*Code Apps'
    }

    It 'validates suppression entries with the documented IDs, scopes and justifications' {
        $configuration = @{
            solutions = @()
            warningSuppressions = @(
                @{ id = 'alm-001'; reason = 'Normalized case and global scope.' }
                @{ id = 'ALM-999'; reason = 'Unknown ID.' }
                @{ id = 'ALM-002'; scope = 'solutions/Example/Child'; reason = 'Bad scope.' }
                @{ id = 'ALM-003'; reason = '   ' }
                'not-a-hashtable'
            )
        }

        $suppressions = @(Get-AlmWarningSuppression -Configuration $configuration)
        $suppressions.Count | Should -Be 1
        $suppressions[0].Id | Should -Be 'ALM-001'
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
            Where-Object Code -eq 'ALM-003'

        @($findings | Where-Object Message -Match 'PAC CLI is set to').Count | Should -Be 1
        @($findings | Where-Object Message -Match "ContosoModule.*differs from the shared default").Count | Should -Be 1
        @($findings | Where-Object Message -Match 'FloatingModule.*floating').Count | Should -Be 1
        $findings[0].DocumentationUrl | Should -Match 'warnings/alm-003-runtime-dependency-advisory\.md$'
    }

    It 'warns about explicit blank tool overrides and prerelease module selectors' {
        $root = Join-Path $TestDrive 'dependency-selectors'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $application = @{
            solutions          = @()
            pacCliVersion      = ''
            scriptDependencies = @{ PreviewModule = 'prerelease' }
        }
        $defaults = @{
            pacCliVersion      = '2.16.1'
            nodeVersion        = '26'
            scriptDependencies = @{ PreviewModule = '1.0.0' }
        }
        $findings = @(Get-AlmConfigurationDiagnostic `
                -Configuration @{ _main = $application; _defaults = $defaults } `
                -RepositoryRoot $root `
                -Facts @{ ComponentCandidates = @(); ApplicationConfiguration = $application; SharedDefaults = $defaults }) |
            Where-Object Code -eq 'ALM-003'

        @($findings | Where-Object Message -Match "PAC CLI is set to '' \(latest stable\)").Count | Should -Be 1
        @($findings | Where-Object Message -Match "PreviewModule.*floating version 'prerelease'").Count | Should -Be 1
    }

    It 'suppresses matching warnings only when a justification is present' {
        $root = Join-Path $TestDrive 'suppression'
        Initialize-DiagnosticTestRepository -Root $root
        $application = @{
            solutions = @(@{ name = 'Example'; mappings = @(); codeApps = @() })
            warningSuppressions = @(
                @{ id = 'ALM-001'; scope = 'solutions/Example'; reason = 'Tracked in a separate project.' }
                @{ id = 'ALM-002'; scope = 'global'; reason = '' }
            )
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $application -RepositoryRoot $root

        $active = @(Get-AlmConfigurationDiagnostic -Configuration $application -RepositoryRoot $root -Facts $facts)
        $all = @(Get-AlmConfigurationDiagnostic -Configuration $application -RepositoryRoot $root -Facts $facts -IncludeSuppressed)

        @($active | Where-Object Code -eq 'ALM-001').Count | Should -Be 0
        $suppressed = @($all | Where-Object { $_.Code -eq 'ALM-001' -and $_.Suppressed })
        $suppressed.Count | Should -Be 2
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
            warningSuppressions = @(@{ id = 'ALM-002'; scope = 'solutions/Example'; reason = 'Scoped only.' })
        }
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $application -RepositoryRoot $root -Facts @{ ComponentCandidates = @(); ApplicationConfiguration = $application; SharedDefaults = @{} })

        @($findings | Where-Object Code -eq 'ALM-002').Count | Should -Be 1
    }

    It 'reports static analysis compliance issues as ALM-100 series warnings and suppresses them' {
        $root = Join-Path $TestDrive 'static-analysis-warnings'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'package.json') -Value '{"name":"fixture","private":true}'
        $defaults = Import-PowerShellDataFile -LiteralPath (Join-Path $script:repoRoot 'alm-config-defaults.psd1')
        $application = @{
            solutions      = @()
            staticAnalysis = @{ ecosystems = $defaults.staticAnalysis.ecosystems }
        }

        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $application -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $application -RepositoryRoot $root -Facts $facts)

        @($facts.StaticAnalysisIssues).Count | Should -BeGreaterThan 0
        $dependencyFinding = @($findings | Where-Object Code -eq 'ALM-100')
        $dependencyFinding.Count | Should -BeGreaterThan 0
        $dependencyFinding[0].ComponentKind | Should -Be 'Static analysis'
        $dependencyFinding[0].ComponentName | Should -Be '.'
        $dependencyFinding[0].DocumentationUrl | Should -Match 'warnings/alm-100-static-analysis-npm-dependency-missing\.md$'
        @($findings | Where-Object Code -eq 'ALM-101').Count | Should -BeGreaterThan 0

        $suppressedApplication = @{
            solutions           = @()
            staticAnalysis      = @{ ecosystems = $defaults.staticAnalysis.ecosystems }
            warningSuppressions = @(@{ id = 'ALM-101'; reason = 'Lint runs in a separate repository.' })
        }
        $suppressedFacts = Get-AlmRepositoryDiagnosticFact -Configuration $suppressedApplication -RepositoryRoot $root
        $active = @(Get-AlmConfigurationDiagnostic -Configuration $suppressedApplication -RepositoryRoot $root -Facts $suppressedFacts)
        $all = @(Get-AlmConfigurationDiagnostic -Configuration $suppressedApplication -RepositoryRoot $root -Facts $suppressedFacts -IncludeSuppressed)

        @($active | Where-Object Code -eq 'ALM-101').Count | Should -Be 0
        @($all | Where-Object { $_.Code -eq 'ALM-101' -and $_.Suppressed }).Count | Should -BeGreaterThan 0
        @($active | Where-Object Code -eq 'ALM-100').Count | Should -BeGreaterThan 0
    }

    It 'tells a legacy .NET Framework project to set AnalysisMode for ALM-111' {
        $root = Join-Path $TestDrive 'static-analysis-legacy-analysis-mode'
        $projectDirectory = Join-Path $root 'src/Legacy'
        New-Item -ItemType Directory -Path $projectDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $projectDirectory 'Legacy.csproj') -Value @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
    <AnalysisLevel>latest-Recommended</AnalysisLevel>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.CodeAnalysis.NetAnalyzers" Version="9.0.0" />
    <PackageReference Include="ALM4Dataverse.DataverseAnalyzers" Version="1.0.0" />
  </ItemGroup>
</Project>
'@
        $defaults = Import-PowerShellDataFile -LiteralPath (Join-Path $script:repoRoot 'alm-config-defaults.psd1')
        $application = @{
            solutions      = @()
            staticAnalysis = @{ ecosystems = $defaults.staticAnalysis.ecosystems }
        }

        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $application -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $application -RepositoryRoot $root -Facts $facts |
                Where-Object Code -eq 'ALM-111')

        $findings.Count | Should -Be 1
        $findings[0].ComponentName | Should -Be 'src/Legacy/Legacy.csproj'
        $findings[0].Fix | Should -Match 'legacy \.NET Framework project must set AnalysisMode'
        $findings[0].Fix | Should -Not -Match 'or set AnalysisLevel'
    }

    It 'assigns every rule a unique ID and its own documentation page' {
        $rules = @(Get-AlmConfigurationDiagnosticRuleDefinition)
        $indexPath = Join-Path $script:repoRoot 'docs/config/configuration-warnings.md'
        $index = Get-Content -LiteralPath $indexPath -Raw

        $rules.Count | Should -BeGreaterThan 0
        @($rules.Code | Group-Object | Where-Object Count -gt 1).Count | Should -Be 0
        foreach ($rule in $rules) {
            $rule.Code | Should -Match '^ALM-\d{3}$'
            $url = Get-AlmConfigurationWarningDocumentationUrl -Code $rule.Code
            $url | Should -Match '/docs/config/warnings/alm-\d{3}-[a-z0-9-]+\.md$'
            Get-AlmConfigurationWarningDocumentationUrl -Code $rule.Code -Ref 'refs/tags/v1.2.3' |
                Should -Match '/blob/refs/tags/v1\.2\.3/docs/config/warnings/'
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

        $mappingResult = $result | Where-Object Code -eq 'ALM-001'
        $mappingResult.Status | Should -Be 'NotAssessed'
        $mappingResult.Reason | Should -Match 'ComponentCandidates'
        ($result | Where-Object Code -eq 'ALM-003').Status | Should -Be 'NotAssessed'
        $findings.Count | Should -Be 0
    }
}

Describe 'Shared repository configuration rules' {
    It 'reports missing Dataverse solutions unless the repository opts out' {
        $root = Join-Path $TestDrive 'no-solution'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration @{ solutions = @() } -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration @{ solutions = @() } -RepositoryRoot $root -Facts $facts)
        @($findings | Where-Object Code -eq 'ALM-004').Count | Should -Be 1

        $optedOut = @{ solutions = @(); requiresDataverse = $false }
        $optedOutFacts = Get-AlmRepositoryDiagnosticFact -Configuration $optedOut -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $optedOut -RepositoryRoot $root -Facts $optedOutFacts | Where-Object Code -eq 'ALM-004').Count | Should -Be 0
    }

    It 'warns when Dataverse is disabled while Dataverse-dependent settings are configured' {
        $root = Join-Path $TestDrive 'dataverse-disabled-dependent-settings'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = @{
            requiresDataverse    = $false
            solutions            = @(@{ name = 'Example' })
            d365Apps             = @(@{ uniqueName = 'msdyn_SalesApp' })
            data                 = @( @{ tableName = 'contact' } )
            organizationSettings = @{ iscustomcontrolsincanvasappsenabled = $true }
            cmrApps              = @(@{ key = 'contacts' })
            hooks                = @{}
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts |
                Where-Object Code -eq 'ALM-044')

        $findings.Count | Should -Be 1
        $findings[0].Title | Should -Be 'Settings that need Dataverse are configured while Dataverse is disabled'
        $findings[0].ComponentKind | Should -Be 'Dataverse requirement'
        $findings[0].ComponentName | Should -Be 'requiresDataverse'
        $findings[0].Message | Should -Match 'solutions, d365Apps, data, organizationSettings'
        $findings[0].Message | Should -Not -Match 'cmrApps'
        $findings[0].Fix | Should -Match 'Remove the listed settings'
        $findings[0].DocumentationUrl | Should -Match 'warnings/alm-044-dataverse-dependent-settings-with-dataverse-disabled\.md$'

        $emptyDependentConfiguration = @{
            requiresDataverse    = $false
            solutions            = @()
            d365Apps             = @()
            data                 = @()
            organizationSettings = @{}
            modules              = @()
            securityAssignments  = @{}
            usePackageDeployer   = $false
            cmrApps              = @(@{ key = 'contacts' })
            assets               = @('hooks')
            hooks                = @{}
        }
        $emptyFacts = Get-AlmRepositoryDiagnosticFact -Configuration $emptyDependentConfiguration -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $emptyDependentConfiguration -RepositoryRoot $root -Facts $emptyFacts |
                Where-Object Code -eq 'ALM-044').Count | Should -Be 0

        $packageDeployerConfiguration = @{
            requiresDataverse  = $false
            usePackageDeployer = $true
            hooks              = @{}
        }
        $packageDeployerFacts = Get-AlmRepositoryDiagnosticFact -Configuration $packageDeployerConfiguration -RepositoryRoot $root
        $packageDeployerFindings = @(Get-AlmConfigurationDiagnostic -Configuration $packageDeployerConfiguration -RepositoryRoot $root -Facts $packageDeployerFacts |
                Where-Object Code -eq 'ALM-044')
        $packageDeployerFindings.Count | Should -Be 1
        $packageDeployerFindings[0].Message | Should -Match 'usePackageDeployer'

        $emptyNormalizedConfiguration = @{
            requiresDataverse   = $false
            securityAssignments = @{
                securityRoles          = @()
                columnSecurityProfiles = @()
                teamMemberships        = @()
                excludeEnvironments    = @()
                maxParallel            = 1
            }
            hooks = @{}
        }
        $emptyNormalizedFacts = Get-AlmRepositoryDiagnosticFact -Configuration $emptyNormalizedConfiguration -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $emptyNormalizedConfiguration -RepositoryRoot $root -Facts $emptyNormalizedFacts |
                Where-Object Code -eq 'ALM-044').Count | Should -Be 0

        $excludedConfiguration = @{
            requiresDataverse   = $false
            securityAssignments = @{
                securityRoles          = @()
                columnSecurityProfiles = @()
                teamMemberships        = @()
                excludeEnvironments    = @('DEV')
                maxParallel            = 1
            }
            hooks = @{}
        }
        $excludedFacts = Get-AlmRepositoryDiagnosticFact -Configuration $excludedConfiguration -RepositoryRoot $root
        $excludedFindings = @(Get-AlmConfigurationDiagnostic -Configuration $excludedConfiguration -RepositoryRoot $root -Facts $excludedFacts |
                Where-Object Code -eq 'ALM-044')
        $excludedFindings.Count | Should -Be 1
        $excludedFindings[0].Message | Should -Match 'securityAssignments'

        $enabledConfiguration = @{
            requiresDataverse = $true
            solutions         = @(@{ name = 'Example' })
        }
        $enabledFacts = Get-AlmRepositoryDiagnosticFact -Configuration $enabledConfiguration -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $enabledConfiguration -RepositoryRoot $root -Facts $enabledFacts |
                Where-Object Code -eq 'ALM-044').Count | Should -Be 0

        $suppressedConfiguration = @{}
        foreach ($key in $configuration.Keys) { $suppressedConfiguration[$key] = $configuration[$key] }
        $suppressedConfiguration['warningSuppressions'] = @(@{ id = 'ALM-044'; scope = 'global'; reason = 'Accepted for this check.' })
        $suppressedFacts = Get-AlmRepositoryDiagnosticFact -Configuration $suppressedConfiguration -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $suppressedConfiguration -RepositoryRoot $root -Facts $suppressedFacts |
                Where-Object Code -eq 'ALM-044').Count | Should -Be 0
    }

    It 'reads managed identity records and bindings from unpacked solution files' {
        $root = Join-Path $TestDrive 'managed-identity-source'
        $solution = Join-Path $root 'solutions/Example'
        New-Item -ItemType Directory -Path (Join-Path $solution 'managedidentities'), (Join-Path $solution 'pluginpackages/contoso_pkg'), (Join-Path $solution 'PluginAssemblies') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solution 'managedidentities/keyvault.meta.xml') -Value @'
<managedidentity managedidentityid="11111111-2222-3333-4444-555555555555">
  <name>contoso-keyvault</name>
</managedidentity>
'@
        Set-Content -LiteralPath (Join-Path $solution 'pluginpackages/contoso_pkg/pluginpackage.xml') -Value @'
<pluginpackage uniquename="Contoso.Plugins">
  <managedidentityid>11111111-2222-3333-4444-555555555555</managedidentityid>
</pluginpackage>
'@
        Set-Content -LiteralPath (Join-Path $solution 'PluginAssemblies/Contoso.Plugins.dll.data.xml') -Value @'
<PluginAssembly FullName="Contoso.Plugins, Version=1.0.0.0">
  <ManagedIdentityId>11111111-2222-3333-4444-555555555555</ManagedIdentityId>
</PluginAssembly>
'@

        $source = Get-AlmSolutionManagedIdentitySource -SolutionName Example -RepositoryRoot $root

        $source.Exists | Should -BeTrue
        @($source.Records).Count | Should -Be 1
        $source.Records[0].Name | Should -Be 'contoso-keyvault'
        @($source.Components).Count | Should -Be 2
        @(Get-AlmSolutionManagedIdentitySource -SolutionName Missing -RepositoryRoot $root)[0].Exists | Should -BeFalse
    }

    It 'warns about managed identity configuration issues from files' {
        $root = Join-Path $TestDrive 'managed-identity-rules'
        $solution = Join-Path $root 'solutions/Bound'
        New-Item -ItemType Directory -Path (Join-Path $solution 'managedidentities'), (Join-Path $solution 'pluginpackages/contoso_pkg'), (Join-Path $solution 'PluginAssemblies') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solution 'managedidentities/keyvault.meta.xml') -Value @'
<managedidentity managedidentityid="11111111-2222-3333-4444-555555555555">
  <name>bound-identity</name>
</managedidentity>
'@
        Set-Content -LiteralPath (Join-Path $solution 'managedidentities/extra.meta.xml') -Value @'
<managedidentity managedidentityid="22222222-3333-4444-5555-666666666666">
  <name>extra-identity</name>
</managedidentity>
'@
        Set-Content -LiteralPath (Join-Path $solution 'pluginpackages/contoso_pkg/pluginpackage.xml') -Value @'
<pluginpackage uniquename="Contoso.Plugins">
  <managedidentityid>11111111-2222-3333-4444-555555555555</managedidentityid>
</pluginpackage>
'@
        Set-Content -LiteralPath (Join-Path $solution 'PluginAssemblies/Contoso.Plugins.dll.data.xml') -Value @'
<PluginAssembly FullName="Contoso.Plugins, Version=1.0.0.0">
  <ManagedIdentityId>11111111-2222-3333-4444-555555555555</ManagedIdentityId>
</PluginAssembly>
'@
        $noSetting = Join-Path $root 'solutions/NoSetting'
        New-Item -ItemType Directory -Path (Join-Path $noSetting 'managedidentities') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $noSetting 'managedidentities/stale.meta.xml') -Value @'
<managedidentity managedidentityid="33333333-4444-5555-6666-777777777777">
  <name>stale-identity</name>
</managedidentity>
'@
        $asserted = Join-Path $root 'solutions/Asserted'
        New-Item -ItemType Directory -Path (Join-Path $asserted 'managedidentities') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $asserted 'managedidentities/asserted.meta.xml') -Value @'
<managedidentity managedidentityid="44444444-5555-6666-7777-888888888888">
  <name>asserted-identity</name>
</managedidentity>
'@

        $configuration = @{
            solutions = @(
                @{
                    name = 'Bound'
                    managedIdentities = @(
                        @{ name = 'bound-identity'; applicationId = '$(APP_ID)'; tenantId = '$(TENANT_ID)'; component = @{ type = 'PluginPackage'; name = 'Contoso.Plugins' } }
                        @{ name = 'missing-record'; applicationId = '11111111-1111-1111-1111-111111111111'; federatedCredentialCheck = 'error'; component = @{ type = 'PluginPackage'; name = 'missing_pkg' } }
                        @{ applicationId = 'not-a-guid' }
                        @{ name = 'bound-identity'; applicationId = '$(APP_ID)'; component = @{ type = 'PluginPackage'; name = 'other_pkg' } }
                        @{ name = 'bound-identity'; applicationId = '$(APP_ID)' }
                    )
                }
                @{ name = 'NoSetting' }
                @{ name = 'Asserted'; managedIdentities = @() }
                @{ name = 'MissingSource'; managedIdentities = @(@{ name = 'ghost'; applicationId = '$(APP_ID)' }) }
            )
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)
        foreach ($code in @('ALM-005', 'ALM-006', 'ALM-007', 'ALM-008', 'ALM-009', 'ALM-010', 'ALM-011', 'ALM-012', 'ALM-013', 'ALM-014', 'ALM-015')) {
            @($findings | Where-Object Code -eq $code).Count | Should -BeGreaterThan 0 -Because $code
        }
        ($findings | Where-Object Code -eq 'ALM-014').Message | Should -Match 'extra-identity'
        ($findings | Where-Object Code -eq 'ALM-013').Message | Should -Match 'Contoso.Plugins'

        $liveFacts = @{
            ManagedIdentityCatalog          = $facts['ManagedIdentityCatalog']
            ManagedIdentityEnvironmentNames = @('DEV', 'TEST')
        }
        $liveFindings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $liveFacts | Where-Object Code -eq 'ALM-016')
        $boundApp = @($liveFindings | Where-Object { $_.ComponentName -eq 'APP_ID' -and $_.SolutionName -eq 'Bound' })
        $boundApp.Count | Should -Be 1
        @($liveFindings | Where-Object ComponentName -eq 'TENANT_ID').Count | Should -Be 1
        $boundApp[0].Message | Should -Match 'DEV, TEST'
        $boundApp[0].Message | Should -Match "managed identity 'bound-identity'"
    }

    It 'warns about missing or unreadable CMR source metadata and configuration files' {
        $root = Join-Path $TestDrive 'cmr-metadata'
        New-Item -ItemType Directory -Path (Join-Path $root 'cmr-apps/bad'), (Join-Path $root 'cmr-apps/ok'), (Join-Path $root 'cmr-apps/good') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'cmr-apps/bad/ms.config.json') -Value '{ not-json'
        Set-Content -LiteralPath (Join-Path $root 'cmr-apps/ok/ms.config.json') -Value '{"connectionReferences":{}}'
        Set-Content -LiteralPath (Join-Path $root 'cmr-apps/good/ms.config.json') -Value '{"connectionReferences":{}}'
        Set-Content -LiteralPath (Join-Path $root 'cmr-apps/good/settings.json') -Value '{}'
        $configuration = @{
            cmrApps = @(
                @{ key = 'missing'; displayName = 'Missing App' }
                @{ key = 'bad'; displayName = 'Bad App' }
                @{ key = 'ok'; displayName = 'Ok App'; configurationFiles = @('public/missing.json') }
                @{ key = 'good'; displayName = 'Good App'; configurationFiles = @('settings.json') }
            )
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)
        @($findings | Where-Object Code -eq 'ALM-017').Message | Should -Match 'cmr-apps/missing/ms.config.json'
        @($findings | Where-Object Code -eq 'ALM-018').Message | Should -Match 'could not be read'
        @($findings | Where-Object Code -eq 'ALM-019').Message | Should -Match "lists configuration file 'public/missing.json', but cmr-apps/ok/public/missing.json does not exist"
        @($findings | Where-Object { $_.Code -in @('ALM-017', 'ALM-018', 'ALM-019') -and $_.ComponentName -eq 'good' }).Count | Should -Be 0
    }

    It 'warns about incomplete Playwright configuration and test folders' {
        $root = Join-Path $TestDrive 'playwright-rules'
        New-Item -ItemType Directory -Path (Join-Path $root 'tests/empty') -Force | Out-Null
        $configuration = @{
            playwright = @{
                enabled         = $true
                path            = 'tests/missing'
                runOn           = @()
                accounts        = @()
                environmentMode = 'OptIn'
                environments    = @()
            }
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)
        foreach ($code in @('ALM-020', 'ALM-021', 'ALM-023', 'ALM-025')) {
            @($findings | Where-Object Code -eq $code).Count | Should -Be 1 -Because $code
        }

        $emptyConfig = @{ playwright = @{ enabled = $true; path = 'tests/empty'; runOn = @('preExport'); accounts = @('maker'); environments = @('TEST') } }
        $emptyFacts = Get-AlmRepositoryDiagnosticFact -Configuration $emptyConfig -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $emptyConfig -RepositoryRoot $root -Facts $emptyFacts | Where-Object Code -eq 'ALM-024').Count | Should -Be 1
        $unsafeConfig = @{ playwright = @{ enabled = $true; path = '../outside'; runOn = @('preExport'); accounts = @('maker'); environments = @('TEST') } }
        $unsafeFacts = Get-AlmRepositoryDiagnosticFact -Configuration $unsafeConfig -RepositoryRoot $root
        $unsafe = @(Get-AlmConfigurationDiagnostic -Configuration $unsafeConfig -RepositoryRoot $root -Facts $unsafeFacts)
        @($unsafe | Where-Object Code -eq 'ALM-022').Count | Should -Be 1
        @($unsafe | Where-Object { $_.Code -in @('ALM-023', 'ALM-024') }).Count | Should -Be 0
        $disabledConfig = @{ playwright = @{ enabled = $false; path = 'tests/missing' } }
        $disabledFacts = @{ ApplicationConfiguration = $disabledConfig; PlaywrightRepositoryRoot = $root }
        @(Get-AlmConfigurationDiagnostic -Configuration $disabledConfig -RepositoryRoot $root -Facts $disabledFacts | Where-Object { $_.Code -like 'ALM-02*' }).Count | Should -Be 0
    }

    It 'warns about security assignment broad effects and suppresses them by ID' {
        $root = Join-Path $TestDrive 'security-rules'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = @{
            securityAssignments = @{
                excludeEnvironments = @('*')
                securityRoles = @(
                    @{ mode = 'Replace'; roles = @('Role A'); principal = @{ type = 'Team'; name = 'Default Team'; systemManaged = $true } }
                )
                columnSecurityProfiles = @(@{ name = 'Profile'; principal = @{ type = 'Team'; name = 'Default Team'; systemManaged = $true } })
                teamMemberships = @(@{ team = @{ name = 'Owner Team' }; principal = @{ type = 'Team'; name = 'Default Team'; systemManaged = $true } })
            }
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)
        @($findings | Where-Object Code -eq 'ALM-027').Count | Should -Be 1
        @($findings | Where-Object Code -eq 'ALM-028').Count | Should -Be 3
        @($findings | Where-Object Code -eq 'ALM-029').Count | Should -Be 1
        ($findings | Where-Object Code -eq 'ALM-029').Message | Should -Match 'Replace security role rule removes'

        $suppressed = @{
            securityAssignments   = $configuration['securityAssignments']
            warningSuppressions = @(@{ id = 'ALM-029'; scope = 'global'; reason = 'Reviewed replacement.' })
        }
        $suppressedFacts = Get-AlmRepositoryDiagnosticFact -Configuration $suppressed -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $suppressed -RepositoryRoot $root -Facts $suppressedFacts | Where-Object Code -eq 'ALM-029').Count | Should -Be 0
    }

    It 'warns when environment value variables files use the current branch' {
        $root = Join-Path $TestDrive 'environment-value-branch'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = @{
            environmentValueSources = @{
                variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.json'; branch = '' } }
                environments = @{
                    TEST = @{ variables = @{ mode = 'repository'; file = @{ path = 'environments/test.json' } } }
                    PROD = @{ variables = @{ mode = 'repository'; file = @{ path = 'environments/prod.json'; branch = 'values' } } }
                }
            }
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts | Where-Object Code -eq 'ALM-030')
        @($findings | Where-Object ComponentName -eq 'variables').Count | Should -Be 1
        @($findings | Where-Object ComponentName -eq 'TEST').Count | Should -Be 1
        @($findings | Where-Object ComponentName -eq 'PROD').Count | Should -Be 0

        $branchConfig = @{ environmentValueSources = @{ variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.json'; branch = 'values' } } } }
        $branchFacts = Get-AlmRepositoryDiagnosticFact -Configuration $branchConfig -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $branchConfig -RepositoryRoot $root -Facts $branchFacts | Where-Object Code -eq 'ALM-030').Count | Should -Be 0

        $overrideConfig = @{
            environmentValueSources = @{
                variables    = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.json'; branch = 'values' } }
                environments = @{
                    TEST = @{ variables = @{ mode = 'repository'; file = @{ path = 'environments/test.json'; branch = '' } } }
                    PROD = @{ variables = @{ mode = 'repository'; file = @{ path = 'environments/prod.json' } } }
                    UAT  = @{ variables = @{ mode = 'repository'; file = @{ path = 'environments/uat.json'; branch = $null } } }
                }
            }
        }
        $overrideFacts = Get-AlmRepositoryDiagnosticFact -Configuration $overrideConfig -RepositoryRoot $root
        $overrideFindings = @(Get-AlmConfigurationDiagnostic -Configuration $overrideConfig -RepositoryRoot $root -Facts $overrideFacts | Where-Object Code -eq 'ALM-030')
        @($overrideFindings | Where-Object ComponentName -eq 'TEST').Count | Should -Be 1
        @($overrideFindings | Where-Object ComponentName -eq 'PROD').Count | Should -Be 0
        @($overrideFindings | Where-Object ComponentName -eq 'UAT').Count | Should -Be 0
    }

    It 'reports unavailable shared defaults without marking other dependency rules assessed' {
        $root = Join-Path $TestDrive 'shared-defaults-unavailable'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = @{ solutions = @(@{ name = 'Example' }) }
        $result = @(Get-AlmConfigurationDiagnosticResult -Configuration $configuration -RepositoryRoot $root -Facts @{ SharedDefaultsAvailable = $false; ApplicationConfiguration = $configuration })
        ($result | Where-Object Code -eq 'ALM-039').Findings.Count | Should -Be 1
        ($result | Where-Object Code -eq 'ALM-039').Findings[0].Message | Should -Match 'alm-config-defaults\.psd1'
        $named = @(Get-AlmConfigurationDiagnosticResult -Configuration $configuration -RepositoryRoot $root -Facts @{ SharedDefaultsAvailable = $false; SharedDefaultsSource = "'shared' at 'v1.0.0'"; ApplicationConfiguration = $configuration })
        ($named | Where-Object Code -eq 'ALM-039').Findings[0].Message | Should -Match "'shared' at 'v1\.0\.0'"
        $available = @(Get-AlmConfigurationDiagnosticResult -Configuration $configuration -RepositoryRoot $root -Facts @{ SharedDefaultsAvailable = $true; ApplicationConfiguration = $configuration })
        ($available | Where-Object Code -eq 'ALM-039').Findings.Count | Should -Be 0
    }

    It 'warns about unmapped JavaScript and HTML web resources in solution files' {
        $root = Join-Path $TestDrive 'script-web-resources'
        $solution = Join-Path $root 'solutions/Example'
        New-Item -ItemType Directory -Path (Join-Path $solution 'WebResources/contoso_portal'), (Join-Path $solution 'WebResources/contoso_other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solution 'customizations.xml') -Value @'
<ImportExportXml>
  <WebResources>
    <WebResource>
      <Name>contoso_portal/main.mjs</Name>
      <DisplayName>Portal Module</DisplayName>
      <WebResourceType>3</WebResourceType>
    </WebResource>
    <WebResource>
      <Name>contoso_portal/index.html</Name>
      <DisplayName>Portal Page</DisplayName>
      <WebResourceType>1</WebResourceType>
    </WebResource>
  </WebResources>
</ImportExportXml>
'@
        Set-Content -LiteralPath (Join-Path $solution 'WebResources/contoso_other/helper.js') -Value 'helper'
        Set-Content -LiteralPath (Join-Path $solution 'WebResources/contoso_other/snippet.htm') -Value '<html />'
        Set-Content -LiteralPath (Join-Path $solution 'WebResources/contoso_other/readme.css') -Value 'body {}'
        $configuration = @{ solutions = @(@{ name = 'Example'; mappings = @() }) }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)
        @($findings | Where-Object Code -eq 'ALM-040').Count | Should -Be 2
        @($findings | Where-Object Code -eq 'ALM-041').Count | Should -Be 2
        (@($findings | Where-Object Code -eq 'ALM-040').Message -join ' ') | Should -Match 'JavaScript web resource'
        (@($findings | Where-Object Code -eq 'ALM-041').Message -join ' ') | Should -Match 'HTML web resource'
        @($findings | Where-Object { $_.Code -eq 'ALM-040' -and $_.ComponentName -eq 'helper.js' }).Count | Should -Be 1
        @($findings | Where-Object { $_.Code -eq 'ALM-040' -and $_.ComponentName -eq 'Portal Module' }).Count | Should -Be 1
        @($findings | Where-Object { $_.Code -eq 'ALM-041' -and $_.ComponentName -eq 'Portal Page' }).Count | Should -Be 1
        @($findings | Where-Object { $_.ComponentName -match 'readme\.css' }).Count | Should -Be 0

        $mapped = @{
            solutions = @(@{
                    name     = 'Example'
                    mappings = @(
                        @{ type = 'Folder'; source = 'webresources/portal'; destination = 'WebResources/contoso_portal' }
                        @{ type = 'FileToFile'; source = 'webresources/other/helper.js'; destination = 'WebResources/contoso_other/helper.js' }
                        @{ type = 'Folder'; source = 'webresources/other'; destination = 'WebResources/contoso_other' }
                    )
                })
        }
        $mappedFacts = Get-AlmRepositoryDiagnosticFact -Configuration $mapped -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $mapped -RepositoryRoot $root -Facts $mappedFacts | Where-Object { $_.Code -in @('ALM-040', 'ALM-041') }).Count | Should -Be 0
    }

    It 'warns about environment variable definitions without new metadata and with current values' {
        $root = Join-Path $TestDrive 'environment-variable-files'
        $solution = Join-Path $root 'solutions/Example'
        $definitionPath = Join-Path $solution 'Entities/environmentvariabledefinition/contoso_old'
        $valuePath = Join-Path $solution 'Entities/environmentvariablevalue/contoso_old'
        New-Item -ItemType Directory -Path $definitionPath, $valuePath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $definitionPath 'environmentvariabledefinition.xml') -Value @'
<environmentvariabledefinition schemaname="contoso_old">
  <displayname default="Old" />
  <isrequired>0</isrequired>
</environmentvariabledefinition>
'@
        Set-Content -LiteralPath (Join-Path $definitionPath 'environmentvariabledefinition.md') -Value 'ignore'
        $updatedPath = Join-Path $solution 'Entities/environmentvariabledefinition/contoso_new'
        New-Item -ItemType Directory -Path $updatedPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $updatedPath 'environmentvariabledefinition.xml') -Value @'
<environmentvariabledefinition schemaname="contoso_new">
  <hint default="Example value" />
  <isrequired>1</isrequired>
  <learnmoreurl>https://example.invalid/runbook</learnmoreurl>
</environmentvariabledefinition>
'@
        Set-Content -LiteralPath (Join-Path $valuePath 'environmentvariablevalue.xml') -Value '<environmentvariablevalue><schemaname>contoso_old</schemaname><value>secret-current-value</value></environmentvariablevalue>'
        $configuration = @{ solutions = @(@{ name = 'Example'; mappings = @() }) }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)
        $metadataFindings = @($findings | Where-Object Code -eq 'ALM-042')
        $metadataFindings.Count | Should -Be 1
        $metadataFindings[0].ComponentName | Should -Be 'contoso_old'
        $metadataFindings[0].Message | Should -Match 'has no Required, hint, Learn more URL, input control or validation settings'
        $valueFindings = @($findings | Where-Object Code -eq 'ALM-043')
        $valueFindings.Count | Should -Be 1
        $valueFindings[0].ComponentName | Should -Be 'contoso_old'
        $valueFindings[0].Message | Should -Not -Match 'secret-current-value'

        $clean = @{ solutions = @(@{ name = 'Clean'; mappings = @() }) }
        $cleanRoot = Join-Path $TestDrive 'environment-variable-clean'
        New-Item -ItemType Directory -Path (Join-Path $cleanRoot 'solutions/Clean') -Force | Out-Null
        $cleanFacts = Get-AlmRepositoryDiagnosticFact -Configuration $clean -RepositoryRoot $cleanRoot
        @(Get-AlmConfigurationDiagnostic -Configuration $clean -RepositoryRoot $cleanRoot -Facts $cleanFacts | Where-Object { $_.Code -in @('ALM-042', 'ALM-043') }).Count | Should -Be 0

        $caseRoot = Join-Path $TestDrive 'environment-variable-case'
        $caseSolution = Join-Path $caseRoot 'solutions/CaseSolution'
        New-Item -ItemType Directory -Path (Join-Path $caseSolution 'Other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $caseSolution 'Other/Customizations.xml') -Value '<ImportExportXml><Entities><EnvironmentVariableDefinition><schemaname>case_defined</schemaname><isrequired>0</isrequired></EnvironmentVariableDefinition><EnvironmentVariableValue><schemaname>case_defined</schemaname><value>secret-current-value</value></EnvironmentVariableValue></Entities></ImportExportXml>'
        $caseConfiguration = @{ solutions = @(@{ name = 'CaseSolution'; mappings = @() }) }
        $caseFacts = Get-AlmRepositoryDiagnosticFact -Configuration $caseConfiguration -RepositoryRoot $caseRoot
        $caseFindings = @(Get-AlmConfigurationDiagnostic -Configuration $caseConfiguration -RepositoryRoot $caseRoot -Facts $caseFacts)
        @($caseFindings | Where-Object Code -eq 'ALM-042').Count | Should -Be 1
        @($caseFindings | Where-Object Code -eq 'ALM-043').Count | Should -Be 1
    }
}

Describe 'Shared repository project diagnostics' {
    BeforeAll {
        function Initialize-DiagnosticProjectRoot {
            param([Parameter()][string]$Prefix = "project-$([guid]::NewGuid().ToString('N'))")

            $root = Join-Path $TestDrive $Prefix
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            return $root
        }

        function Add-DiagnosticNpmProject {
            param(
                [Parameter(Mandatory)][string]$Root,
                [Parameter()][string]$RelativePath = '.',
                [Parameter()][string]$PackageJson = '{"name":"fixture","private":true}',
                [Parameter()][string[]]$Files = @()
            )

            $projectPath = if ($RelativePath -eq '.') { $Root } else { Join-Path $Root $RelativePath }
            New-Item -ItemType Directory -Path $projectPath -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $projectPath 'package.json') -Value $PackageJson -Encoding utf8
            foreach ($relativeFile in @($Files)) {
                $filePath = Join-Path $projectPath ($relativeFile -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                New-Item -ItemType Directory -Path (Split-Path -Parent $filePath) -Force | Out-Null
                Set-Content -LiteralPath $filePath -Value 'fixture' -Encoding utf8
            }
            return $projectPath
        }

        function Add-DiagnosticDotnetProject {
            param(
                [Parameter(Mandatory)][string]$Root,
                [Parameter(Mandatory)][string]$RelativePath,
                [Parameter()][string]$ProjectXml = '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net8.0</TargetFramework></PropertyGroup></Project>',
                [Parameter()][string[]]$Files = @()
            )

            $projectPath = Join-Path $Root ($RelativePath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
            $projectDirectory = Split-Path -Parent $projectPath
            New-Item -ItemType Directory -Path $projectDirectory -Force | Out-Null
            Set-Content -LiteralPath $projectPath -Value $ProjectXml -Encoding utf8
            foreach ($relativeFile in @($Files)) {
                $filePath = Join-Path $projectDirectory ($relativeFile -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                New-Item -ItemType Directory -Path (Split-Path -Parent $filePath) -Force | Out-Null
                Set-Content -LiteralPath $filePath -Value 'fixture' -Encoding utf8
            }
            return $projectPath
        }
    }

    It 'reports npm projects without test files or a usable test script' {
        $root = Initialize-DiagnosticProjectRoot
        Add-DiagnosticNpmProject -Root $root -RelativePath 'placeholder' -PackageJson '{"name":"placeholder","scripts":{"test":"echo \"Error: no test specified\" && exit 1"}}' | Out-Null
        Add-DiagnosticNpmProject -Root $root -RelativePath 'scripted' -PackageJson '{"name":"scripted","scripts":{"test":"vitest run"}}' | Out-Null
        Add-DiagnosticNpmProject -Root $root -RelativePath 'spec-file' -Files @('src/example.spec.ts') | Out-Null
        Add-DiagnosticNpmProject -Root $root -RelativePath 'directory-test' -Files @('tests/example.js') | Out-Null
        Add-DiagnosticNpmProject -Root $root -RelativePath 'workspace' -PackageJson '{"name":"workspace","private":true,"workspaces":["packages/*"]}' | Out-Null
        Add-DiagnosticNpmProject -Root $root -RelativePath 'workspace/packages/child' | Out-Null
        Add-DiagnosticNpmProject -Root $root -RelativePath 'ignored-dep' -Files @('node_modules/runner/example.test.js') | Out-Null
        Add-DiagnosticNpmProject -Root $root -RelativePath 'invalid' -PackageJson '{ invalid json' | Out-Null

        $configuration = @{ provider = 'GitHub'; solutions = @(); staticAnalysis = @{ exclude = @('excluded/*') } }
        Add-DiagnosticNpmProject -Root $root -RelativePath 'excluded/legacy' | Out-Null
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts | Where-Object Code -eq 'ALM-115')

        @($findings.ComponentName | Sort-Object) | Should -Be @('ignored-dep', 'placeholder', 'workspace/packages/child')
        $findings[0].ComponentKind | Should -Be 'npm project'
        $findings[0].Source | Should -Be 'Repository'
        $findings[0].DocumentationUrl | Should -Match 'warnings/alm-115-npm-project-tests-missing\.md$'
    }

    It 'reports production dotnet projects without test projects or in-project tests' {
        $root = Initialize-DiagnosticProjectRoot
        $libraryXml = @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup><TargetFramework>net8.0</TargetFramework></PropertyGroup>
</Project>
'@
        $testProjectXml = @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup><TargetFramework>net8.0</TargetFramework></PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.0.0" />
    <PackageReference Include="xunit" Version="2.0.0" />
    <ProjectReference Include="..\..\src\Tested\Tested.csproj" />
  </ItemGroup>
</Project>
'@
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'src/Library/Library.csproj' -ProjectXml $libraryXml | Out-Null
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'src/Tested/Tested.csproj' -ProjectXml $libraryXml | Out-Null
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'src/InProject/InProject.csproj' -ProjectXml $libraryXml | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'src/InProject/Tests.cs') -Value '[Fact] public void Works() {}' -Encoding utf8
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'tests/Tested.Tests/Tested.Tests.csproj' -ProjectXml $testProjectXml | Out-Null
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'tests/PropsTest/PropsTest.csproj' -ProjectXml $libraryXml | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'tests/PropsTest/Directory.Build.props') -Value '<Project><PropertyGroup><IsTestProject>true</IsTestProject></PropertyGroup></Project>' -Encoding utf8
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'tests/PackageConfig/PackageConfig.csproj' -ProjectXml $libraryXml | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'tests/PackageConfig/packages.config') -Value '<packages><package id="NUnit" version="4.0.0" /></packages>' -Encoding utf8
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'src/Broken/Broken.csproj' -ProjectXml '<Project>' | Out-Null

        $configuration = @{ provider = 'GitHub'; solutions = @() }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts | Where-Object Code -eq 'ALM-116')

        @($findings.ComponentName | Sort-Object) | Should -Be @('src/Library/Library.csproj')
        $findings[0].ComponentKind | Should -Be '.NET project'
        $findings[0].DocumentationUrl | Should -Match 'warnings/alm-116-dotnet-project-tests-missing\.md$'
    }

    It 'recognizes Dependabot coverage for every detected technology' {
        $root = Initialize-DiagnosticProjectRoot
        Add-DiagnosticNpmProject -Root $root -RelativePath 'app' -Files @('src/app.test.ts') | Out-Null
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'src/Plugins/Plugins.csproj' | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'src/Plugins/Tests.cs') -Value '[Fact] public void Works() {}' -Encoding utf8
        New-Item -ItemType Directory -Path (Join-Path $root '.github/workflows'), (Join-Path $root '.github/actions/build'), (Join-Path $root '.devcontainer'), (Join-Path $root 'infra') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root '.github/workflows/build.yml') -Value 'name: build'
        Set-Content -LiteralPath (Join-Path $root '.github/actions/build/action.yml') -Value 'name: build'
        Set-Content -LiteralPath (Join-Path $root '.devcontainer/devcontainer.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $root 'Dockerfile') -Value 'FROM scratch'
        Set-Content -LiteralPath (Join-Path $root 'infra/main.tf') -Value 'terraform {}'
        New-Item -ItemType Directory -Path (Join-Path $root '.github') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root '.github/dependabot.yml') -Value @'
version: 2
updates:
  - package-ecosystem: "npm" # root manifest
    directory: "/app"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 5
  - package-ecosystem: 'nuget'
    directory: "/src/Plugins"
    schedule:
      interval: daily
  - package-ecosystem: github-actions
    directories: ["/", "/.github/actions/build"]
    schedule:
      interval: weekly
  - package-ecosystem: devcontainers
    directory: "/"
    schedule:
      interval: monthly
  - package-ecosystem: docker
    directory: "/"
    schedule:
      interval: weekly
  - package-ecosystem: terraform
    directory: "/infra"
    schedule:
      interval: weekly
'@

        $configuration = @{ provider = 'GitHub'; solutions = @() }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts | Where-Object Code -eq 'ALM-117')

        $findings.Count | Should -Be 0
        @($facts.DependencyUpdateCoverage).Count | Should -Be 6
        @($facts.DependencyUpdateCoverage | Where-Object { -not $_.IsCovered }).Count | Should -Be 0
    }

    It 'reports missing or disabled Dependabot coverage and requires an Azure DevOps pipeline task' {
        $root = Initialize-DiagnosticProjectRoot
        Add-DiagnosticNpmProject -Root $root -RelativePath 'app' -Files @('src/app.test.ts') | Out-Null
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'src/Libs/Libs.csproj' | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'src/Libs/Tests.cs') -Value '[Fact] public void Works() {}' -Encoding utf8
        New-Item -ItemType Directory -Path (Join-Path $root '.github') -Force | Out-Null
        $dependabotPath = Join-Path $root '.github/dependabot.yml'
        Set-Content -LiteralPath $dependabotPath -Value @'
version: 2
updates:
  - package-ecosystem: "npm"
    directory: "/app"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 0
'@
        $configuration = @{ provider = 'GitHub'; solutions = @() }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts | Where-Object Code -eq 'ALM-117')

        ($findings | Where-Object ComponentName -eq 'npm').Message | Should -Match 'open-pull-requests-limit'
        ($findings | Where-Object ComponentName -eq '.NET / NuGet').Message | Should -Match "has no 'nuget' update entry"

        $azdoConfiguration = @{ provider = 'azDO'; solutions = @() }
        $inactiveFacts = Get-AlmRepositoryDiagnosticFact -Configuration $azdoConfiguration -RepositoryRoot $root
        ($inactiveFacts.DependencyUpdateCoverage | Where-Object Key -eq 'npm').Reason | Should -Match 'not active.*dependabot task'

        New-Item -ItemType Directory -Path (Join-Path $root 'pipelines') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'pipelines/deps.yml') -Value "- task: dependabot@2`n  inputs:`n    mergeStrategy: squash"
        $activeFacts = Get-AlmRepositoryDiagnosticFact -Configuration $azdoConfiguration -RepositoryRoot $root
        ($activeFacts.DependencyUpdateCoverage | Where-Object Key -eq 'npm').Reason | Should -Match 'open-pull-requests-limit'
        ($activeFacts.DependencyUpdateCoverage | Where-Object Key -eq 'nuget').IsCovered | Should -BeFalse
    }

    It 'evaluates Renovate JSONC, managers, enablement and ignored paths' {
        $root = Initialize-DiagnosticProjectRoot
        Add-DiagnosticNpmProject -Root $root -RelativePath 'app' -Files @('src/app.test.ts') | Out-Null
        Add-DiagnosticDotnetProject -Root $root -RelativePath 'src/Libs/Libs.csproj' | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'src/Libs/Tests.cs') -Value '[Fact] public void Works() {}' -Encoding utf8
        Set-Content -LiteralPath (Join-Path $root 'renovate.json') -Value @'
{
  // JSONC comment
  "enabled": true,
  "enabledManagers": [
    "npm",
    "nuget",
  ],
  "ignorePaths": ["legacy/**"],
}
'@
        $configuration = @{ provider = 'GitHub'; solutions = @() }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        @($facts.DependencyUpdateCoverage | Where-Object { -not $_.IsCovered }).Count | Should -Be 0

        Set-Content -LiteralPath (Join-Path $root 'renovate.json') -Value "{ enabled: false, }"
        $disabledFacts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        ($disabledFacts.DependencyUpdateCoverage | Where-Object Key -eq 'npm').Reason | Should -Match 'sets enabled = false'

        Set-Content -LiteralPath (Join-Path $root 'renovate.json') -Value "{ enabledManagers: ['npm',], ignorePaths: ['app/**'], }"
        $limitedFacts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        ($limitedFacts.DependencyUpdateCoverage | Where-Object Key -eq 'nuget').Reason | Should -Match "does not enable the 'nuget' manager"
        ($limitedFacts.DependencyUpdateCoverage | Where-Object Key -eq 'npm').Reason | Should -Match "ignores 'app/package.json'"

        Set-Content -LiteralPath (Join-Path $root 'renovate.json') -Value '{ invalid'
        $invalidFacts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        ($invalidFacts.DependencyUpdateCoverage | Where-Object Key -eq 'npm').Reason | Should -Match 'could not be read'
    }

    It 'recognizes Renovate configuration in package.json and workspace root coverage' {
        $root = Initialize-DiagnosticProjectRoot
        Add-DiagnosticNpmProject -Root $root -RelativePath '.' -PackageJson '{"name":"root","private":true,"workspaces":["packages/*"],"renovate":{"enabledManagers":["npm"]}}' -Files @('package.test.js') | Out-Null
        Add-DiagnosticNpmProject -Root $root -RelativePath 'packages/child' -Files @('child.spec.ts') | Out-Null
        $configuration = @{ provider = 'GitHub'; solutions = @() }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $coverage = @($facts.DependencyUpdateCoverage | Where-Object Key -eq 'npm')

        $coverage.Count | Should -Be 1
        $coverage[0].IsCovered | Should -BeTrue

        $renovate = Get-AlmRenovateConfiguration -RepositoryRoot $root
        $renovate.Path | Should -Be 'package.json'
        @($renovate.EnabledManagers) | Should -Be @('npm')

        Remove-Item -LiteralPath (Join-Path $root 'renovate.json') -ErrorAction SilentlyContinue
        Add-DiagnosticNpmProject -Root $root -RelativePath 'other' -Files @('other.test.ts') | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'renovate.json') -Value '{"enabledManagers":[]}'
        $rootCoverage = @((Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root).DependencyUpdateCoverage | Where-Object Key -eq 'npm')
        $rootCoverage.IsCovered | Should -BeTrue
    }

    It 'parses unindented Dependabot update sequences and finds pipeline tasks in custom folders' {
        $parsed = ConvertFrom-AlmDependabotConfiguration -Content @'
version: 2
updates:
- package-ecosystem: npm
  directory: /
  schedule:
    interval: weekly
- package-ecosystem: nuget
  directory: /src
  schedule:
    interval: weekly
'@
        $parsed.ParseError | Should -Be ''
        @($parsed.Updates).Count | Should -Be 2
        @($parsed.Updates | ForEach-Object Ecosystem) | Should -Contain 'npm'
        @($parsed.Updates | ForEach-Object Ecosystem) | Should -Contain 'nuget'

        $root = Initialize-DiagnosticProjectRoot
        Add-DiagnosticNpmProject -Root $root -RelativePath 'app' -Files @('src/app.test.ts') | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $root '.github') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root '.github/dependabot.yml') -Value @'
version: 2
updates:
- package-ecosystem: npm
  directory: /app
  schedule:
    interval: weekly
  open-pull-requests-limit: 5
'@
        $customPipeline = Join-Path $root 'custom/ci/dependency-updates.yml'
        New-Item -ItemType Directory -Path (Split-Path $customPipeline -Parent) -Force | Out-Null
        Set-Content -LiteralPath $customPipeline -Value "- task: dependabot@2`n  inputs:`n    mergeStrategy: squash"
        $azdoConfiguration = @{ provider = 'azDO'; solutions = @() }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $azdoConfiguration -RepositoryRoot $root
        Test-AlmRepositoryDependabotPipelineTask -RepositoryRoot $root | Should -BeTrue
        ($facts.DependencyUpdateCoverage | Where-Object Key -eq 'npm').IsCovered | Should -BeTrue
    }

    It 'parses Dependabot entries and reports unusable update entries' {
        $empty = ConvertFrom-AlmDependabotConfiguration -Content "version: 2`nupdates: []"
        $empty.ParseError | Should -Be ''
        @($empty.Updates).Count | Should -Be 0

        $missing = ConvertFrom-AlmDependabotConfiguration -Content "version: 2`nregistries: {}`n"
        $missing.ParseError | Should -Match 'updates key was not found'
        $inline = ConvertFrom-AlmDependabotConfiguration -Content "updates: [{ package-ecosystem: npm }]`n"
        $inline.ParseError | Should -Match 'block list'

        $parsed = ConvertFrom-AlmDependabotConfiguration -Content @'
version: 2
updates:
  - package-ecosystem: "npm"
    schedule:
      interval: "weekly"
  - package-ecosystem: "nuget"
    directory: "/src"
  - package-ecosystem: "docker"
    directory: "/"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 0
  - package-ecosystem: "terraform"
    directory: "/infra"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: invalid
  - package-ecosystem: "# not-a-comment"
    directory: "/"
    schedule:
      interval: "weekly"
'@
        $byEcosystem = @{}
        foreach ($update in @($parsed.Updates)) { $byEcosystem[$update.Ecosystem] = $update }
        $byEcosystem['npm'].Enabled | Should -BeFalse
        $byEcosystem['npm'].DisableReason | Should -Be 'has no directory'
        $byEcosystem['nuget'].DisableReason | Should -Be 'has no schedule.interval'
        $byEcosystem['docker'].DisableReason | Should -Match 'open-pull-requests-limit'
        $byEcosystem['terraform'].DisableReason | Should -Match "sets open-pull-requests-limit to 'invalid'"
        $byEcosystem.ContainsKey('# not-a-comment') | Should -BeTrue
    }

    It 'reports malformed metadata as unavailable and applies suppressions and escalation' {
        $root = Initialize-DiagnosticProjectRoot
        Add-DiagnosticNpmProject -Root $root -RelativePath 'app' | Out-Null
        $configuration = @{
            provider           = 'GitHub'
            solutions          = @()
            warningSuppressions = @(@{ id = 'ALM-115'; scope = 'global'; reason = 'Tests live in another repository.' })
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts | Where-Object Code -eq 'ALM-115').Count | Should -Be 0
        @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts -IncludeSuppressed | Where-Object { $_.Code -eq 'ALM-115' -and $_.Suppressed }).Count | Should -Be 1

        $configuration['warningErrors'] = @('ALM-115')
        $configuration.Remove('warningSuppressions')
        $errorFinding = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts | Where-Object Code -eq 'ALM-115')
        $errorFinding.Count | Should -Be 1
        $errorFinding[0].Severity | Should -Be 'Error'
        $errorFinding[0].Escalated | Should -BeTrue

        $result = @(Get-AlmConfigurationDiagnosticResult -Configuration @{ solutions = @() } -RepositoryRoot $root -Facts @{ ApplicationConfiguration = @{} })
        foreach ($code in @('ALM-115', 'ALM-116', 'ALM-117')) {
            ($result | Where-Object Code -eq $code).Status | Should -Be 'NotAssessed' -Because $code
        }
    }
}

Describe 'Shared warning escalation rules' {
    It 'marks configured warning IDs as errors and keeps them visible over suppressions' {
        $root = Join-Path $TestDrive 'warning-errors'
        Initialize-DiagnosticTestRepository -Root $root
        $configuration = @{
            solutions = @(@{ name = 'Example'; mappings = @(); codeApps = @() })
            warningErrors = @('alm-001')
            warningSuppressions = @(@{ id = 'ALM-001'; scope = 'solutions/Example'; reason = 'Accept.' })
        }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts)

        $escalated = @($findings | Where-Object Code -eq 'ALM-001')
        $escalated.Count | Should -Be 2
        $escalated[0].Severity | Should -Be 'Error'
        $escalated[0].Escalated | Should -BeTrue
        $escalated[0].Suppressed | Should -BeFalse
        @(Get-AlmWarningError -Configuration $configuration) | Should -Be @('ALM-001')
    }

    It 'validates warningErrors entries and conflict warnings' {
        $configuration = @{
            warningErrors = @('ALM-001', 'alm-001', 'ALM-999', '', 42)
            warningSuppressions = @(@{ id = 'ALM-001'; scope = 'global'; reason = 'Accept.' })
        }
        $issues = @(Get-AlmWarningErrorIssue -Configuration $configuration)
        @($issues | Where-Object Severity -eq 'warning').Count | Should -Be 5
        ($issues.Message -join ' ') | Should -Match 'repeats'
        ($issues.Message -join ' ') | Should -Match 'ALM-999'
        ($issues.Message -join ' ') | Should -Match 'warningSuppressions entries for that ID are ignored'
        @(Get-AlmWarningErrorIssue -Configuration @{ warningErrors = 'invalid' })[0].Severity | Should -Be 'error'
        @(Get-AlmWarningError -Configuration @{ warningErrors = @('ALM-002') }) | Should -Be @('ALM-002')

        $wildcardIssues = @(Get-AlmWarningErrorIssue -Configuration @{
                warningErrors       = @('ALM-007')
                warningSuppressions = @(@{ id = '*'; scope = 'global'; reason = 'Accept all.' })
            })
        @($wildcardIssues | Where-Object Message -Match "escalates 'ALM-007'.*ignored").Count | Should -Be 1
    }
}

Describe 'Shared live-only configuration rules' {
    It 'marks live-only rules unassessed when repository facts omit live data' {
        $root = Join-Path $TestDrive 'live-unassessed'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = @{ solutions = @(); playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST') } }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $result = @(Get-AlmConfigurationDiagnosticResult -Configuration $configuration -RepositoryRoot $root -Facts $facts)
        $rules = @(Get-AlmConfigurationDiagnosticRuleDefinition)
        foreach ($rule in @($rules | Where-Object { $_.PSObject.Properties['LiveOnly'] -and $_.LiveOnly })) {
            [string]$rule.LiveReason | Should -Not -BeNullOrEmpty -Because $rule.Code
            ($result | Where-Object Code -eq $rule.Code).Status | Should -Be 'NotAssessed'
        }
        @($rules | Where-Object { $_.PSObject.Properties['LiveOnly'] -and $_.LiveOnly }).Count | Should -BeGreaterThan 0
    }

    It 'evaluates live Playwright account values and publication branch mismatches' {
        $root = Join-Path $TestDrive 'live-playwright'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = @{ playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST'); accountAuthentication = 'Certificate' } }
        $facts = @{
            ApplicationConfiguration         = $configuration
            PlaywrightEnvironmentAccountState = @{ TEST = @('ALM_TEST_MAKER_USERNAME') ; PROD = @('ALM_TEST_MAKER_CERTIFICATE') }
        }
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts | Where-Object Code -eq 'ALM-026')
        @($findings | Where-Object ComponentName -eq 'ALM_TEST_MAKER_CERTIFICATE').Count | Should -Be 1
        @($findings | Where-Object ComponentName -eq 'ALM_TEST_MAKER_USERNAME').Count | Should -Be 0
        $completeFacts = @{
            ApplicationConfiguration         = $configuration
            PlaywrightEnvironmentAccountState = @{ TEST = @('ALM_TEST_MAKER_USERNAME', 'ALM_TEST_MAKER_CERTIFICATE') }
        }
        @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $completeFacts | Where-Object Code -eq 'ALM-026').Count | Should -Be 0

        $branchFacts = @{
            EnvironmentValuePublicationBranchState = @(
                @{ Path = 'environments/test.json'; EnvironmentName = 'TEST'; Branch = 'values'; PublishBranch = 'main' }
                @{ Path = 'environments/prod.json'; EnvironmentName = 'PROD'; Branch = 'main'; PublishBranch = 'main' }
            )
        }
        $branchFindings = @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $branchFacts | Where-Object Code -eq 'ALM-031')
        @($branchFindings).Count | Should -Be 1
        $branchFindings[0].Message | Should -Match "environments/test\.json.*TEST.*values.*main"
    }

    It 'evaluates live runtime value and branch protection facts' {
        $root = Join-Path $TestDrive 'live-runtime-branch'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $runtimeFacts = @{
            RuntimeValueRequirementState = @{
                Requirements = @(
                    @{ RuntimeName = 'DataverseEnvVar_contoso_Api'; HasDefaultValue = $false }
                    @{ RuntimeName = 'Optional'; HasDefaultValue = $true }
                )
                Environments = @(
                    @{ Name = 'TEST'; ConfiguredRuntimeNames = @('DataverseEnvVar_contoso_Api') }
                    @{ Name = 'PROD'; ConfiguredRuntimeNames = @() }
                )
            }
            RuntimeValueAssessmentFailure = 'Could not assess runtime values because discovery failed.'
        }
        $runtime = @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $runtimeFacts)
        @($runtime | Where-Object Code -eq 'ALM-032').Count | Should -Be 1
        ($runtime | Where-Object Code -eq 'ALM-032').Message | Should -Match 'PROD: DataverseEnvVar_contoso_Api'
        ($runtime | Where-Object Code -eq 'ALM-032').Message | Should -Not -Match 'TEST'
        @($runtime | Where-Object Code -eq 'ALM-033').Count | Should -Be 1
        ($runtime | Where-Object Code -eq 'ALM-033').Message | Should -Match 'discovery failed'

        $completeRuntime = @{
            RuntimeValueRequirementState = @{
                Requirements = @(@{ RuntimeName = 'DataverseEnvVar_contoso_Api'; HasDefaultValue = $false })
                Environments = @(@{ Name = 'TEST'; ConfiguredRuntimeNames = @('DataverseEnvVar_contoso_Api') })
            }
            RuntimeValueAssessmentFailure = ''
        }
        @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $completeRuntime | Where-Object { $_.Code -in @('ALM-032', 'ALM-033') }).Count | Should -Be 0

        $branchFacts = @{
            BranchProtectionState = @{
                DefaultBranch        = 'main'
                PullRequestsRequired = $true
                BranchStates         = @(@{ BranchName = 'main'; HasDevEnvironment = $true })
            }
        }
        $branchFindings = @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $branchFacts | Where-Object Code -eq 'ALM-034')
        @($branchFindings).Count | Should -Be 2
        $branchFindings[0].Message | Should -Match 'only manages that branch'
        $branchFindings[1].Message | Should -Match 'DEV environment'

        $safeFacts = @{ BranchProtectionState = @{ DefaultBranch = 'main'; PullRequestsRequired = $true; BranchStates = @(@{ BranchName = 'main'; HasDevEnvironment = $false }, @{ BranchName = 'develop'; HasDevEnvironment = $true }) } }
        @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $safeFacts | Where-Object Code -eq 'ALM-034').Count | Should -Be 0
        $notRequiredFacts = @{ BranchProtectionState = @{ DefaultBranch = 'main'; PullRequestsRequired = $false; BranchStates = @(@{ BranchName = 'main'; HasDevEnvironment = $true }) } }
        @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $notRequiredFacts | Where-Object Code -eq 'ALM-034').Count | Should -Be 0
    }

    It 'raises ALM-034 only when the default branch is the sole managed branch' {
        $root = Join-Path $TestDrive 'branch-protection-branch-mapping'
        New-Item -ItemType Directory -Path $root -Force | Out-Null

        $developOnlyFacts = @{
            BranchProtectionState = @{
                DefaultBranch        = 'main'
                PullRequestsRequired = $true
                BranchStates         = @(@{ BranchName = 'develop'; HasDevEnvironment = $true })
            }
        }
        @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $developOnlyFacts | Where-Object Code -eq 'ALM-034').Count | Should -Be 0

        $mainOnlyFacts = @{
            BranchProtectionState = @{
                DefaultBranch        = 'main'
                PullRequestsRequired = $true
                BranchStates         = @(@{ BranchName = 'main'; HasDevEnvironment = $false })
            }
        }
        $mainOnlyFindings = @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $mainOnlyFacts | Where-Object Code -eq 'ALM-034')
        $mainOnlyFindings.Count | Should -Be 1
        $mainOnlyFindings[0].Message | Should -Match 'only manages that branch'

        $devOnDefaultFacts = @{
            BranchProtectionState = @{
                DefaultBranch        = 'main'
                PullRequestsRequired = $true
                BranchStates         = @(
                    @{ BranchName = 'main'; HasDevEnvironment = $true }
                    @{ BranchName = 'develop'; HasDevEnvironment = $true }
                )
            }
        }
        $devOnDefaultFindings = @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $devOnDefaultFacts | Where-Object Code -eq 'ALM-034')
        $devOnDefaultFindings.Count | Should -Be 1
        $devOnDefaultFindings[0].Message | Should -Match 'DEV environment'
        $devOnDefaultFindings[0].Message | Should -Not -Match 'only manages that branch'
    }

    It 'evaluates live deployment identity, service account and federated credential facts' {
        $root = Join-Path $TestDrive 'live-identity'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $environments = @(
            [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://a.example.com'; ServiceAccountUPN = 'shared@example.com'; Credentials = [pscustomobject]@{ ApplicationId = 'app1'; TenantId = 'tenant'; AuthType = 'Secret' } }
            [pscustomobject]@{ ShortName = 'PROD'; Url = 'https://b.example.com'; ServiceAccountUPN = 'SHARED@example.com'; Credentials = [pscustomobject]@{ ApplicationId = 'app1'; TenantId = 'tenant'; AuthType = 'WIF' } }
            [pscustomobject]@{ ShortName = 'UAT'; Url = 'https://c.example.com'; ServiceAccountUPN = 'other@example.com'; Credentials = [pscustomobject]@{ ApplicationId = 'app2'; TenantId = 'tenant'; AuthType = 'Secret' } }
        )
        $facts = @{
            EnvironmentDeploymentConfigurations = $environments
            ServiceAccountValidationIssues      = @('The account is disabled.')
            ServiceAccountUserPrincipalName     = 'shared@example.com'
            FederatedCredentialSetupIssues      = @('Could not add the federated credential.')
        }
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $facts)
        @($findings | Where-Object Code -eq 'ALM-035').Count | Should -Be 2
        @($findings | Where-Object Code -eq 'ALM-036').Count | Should -Be 2
        @($findings | Where-Object Code -eq 'ALM-037').Count | Should -Be 1
        @($findings | Where-Object Code -eq 'ALM-038').Count | Should -Be 1

        $quietFacts = @{
            EnvironmentDeploymentConfigurations = @(
                [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://a.example.com'; Credentials = [pscustomobject]@{ ApplicationId = 'app1'; TenantId = 'tenant'; AuthType = 'WIF' } }
                [pscustomobject]@{ ShortName = 'PROD'; Url = 'https://b.example.com'; Credentials = [pscustomobject]@{ ApplicationId = 'app2'; TenantId = 'tenant'; AuthType = 'WIF' } }
            )
            ServiceAccountValidationIssues  = @()
            FederatedCredentialSetupIssues  = @()
        }
        @(Get-AlmConfigurationDiagnostic -Configuration @{} -RepositoryRoot $root -Facts $quietFacts | Where-Object { $_.Code -in @('ALM-035', 'ALM-036', 'ALM-037', 'ALM-038') }).Count | Should -Be 0
    }
}

Describe 'Package Deployer configuration warnings' {
    It 'warns when Package Deployer runners are unsupported or cannot be confirmed as Windows' {
        $root = Join-Path $TestDrive 'package-deployer-runners'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $base = @{
            provider           = 'GitHub'
            usePackageDeployer = $true
            solutions          = @(@{ name = 'Core' })
        }
        $evaluate = {
            param($Configuration)
            return @(Get-AlmConfigurationDiagnostic -Configuration $Configuration -RepositoryRoot $root -Facts @{ ApplicationConfiguration = $Configuration })
        }

        $defaultFindings = @(& $evaluate $base)
        @($defaultFindings | Where-Object { $_.Code -in @('ALM-118', 'ALM-119') }).Count | Should -Be 0

        $ubuntu = $base.Clone()
        $ubuntu.runner = @{ GitHub = @{ default = @{ runsOn = @('ubuntu-latest') } } }
        $ubuntuFindings = @(& $evaluate $ubuntu | Where-Object Code -eq 'ALM-118')
        $ubuntuFindings.Count | Should -Be 2
        $ubuntuFindings[0].RunnerStatus | Should -Be 'Unsupported'
        $ubuntuFindings[0].RunnerProvider | Should -Be 'GitHub'
        $ubuntuFindings[0].RunnerScope | Should -Be 'build'
        $ubuntuFindings[0].ComponentName | Should -Be 'runner.GitHub.default.runsOn'
        $ubuntuFindings[0].Message | Should -Match "GitHub build runner.*ubuntu-latest.*not Windows"
        $ubuntuFindings[0].Fix | Should -Match 'windows-latest'
        $ubuntuFindings[0].DocumentationUrl | Should -Match 'warnings/alm-118-package-deployer-runner\.md$'

        $scoped = $base.Clone()
        $scoped.runner = @{
            GitHub = @{
                default = @{ runsOn = @('windows-latest') }
                jobs    = @{ deployment = @{ runsOn = @('ubuntu-latest') } }
            }
        }
        $scopedFindings = @(& $evaluate $scoped | Where-Object Code -eq 'ALM-118')
        $scopedFindings.Count | Should -Be 1
        $scopedFindings[0].RunnerScope | Should -Be 'deployment'
        $scopedFindings[0].ComponentName | Should -Be 'runner.GitHub.jobs.deployment.runsOn'

        $unknown = $base.Clone()
        $unknown.runner = @{ GitHub = @{ default = @{ runsOn = @('self-hosted', 'contoso-dataverse') } } }
        $unknownFindings = @(& $evaluate $unknown | Where-Object Code -eq 'ALM-118')
        $unknownFindings.Count | Should -Be 2
        $unknownFindings[0].RunnerStatus | Should -Be 'Unknown'
        $unknownFindings[0].Message | Should -Match 'cannot be confirmed as Windows'

        $azdoBase = @{
            provider           = 'azDO'
            usePackageDeployer = $true
            solutions          = @(@{ name = 'Core' })
        }
        $azdoSupported = $azdoBase.Clone()
        $azdoSupported.runner = @{ azDO = @{ default = @{ pool = @{ vmImage = 'windows-2022' } } } }
        @(& $evaluate $azdoSupported | Where-Object Code -eq 'ALM-118').Count | Should -Be 0
        $azdoSelfHostedOk = $azdoBase.Clone()
        $azdoSelfHostedOk.runner = @{
            azDO = @{
                default = @{ pool = @{ name = 'Contoso-Windows'; demands = @('Agent.OS -equals Windows_NT') } }
                jobs    = @{ deployment = @{ pool = @{ name = 'Contoso-Windows'; demands = @('Agent.OS -equals Windows_NT') } } }
            }
        }
        @(& $evaluate $azdoSelfHostedOk | Where-Object Code -eq 'ALM-118').Count | Should -Be 0

        $azdoUnsupported = $azdoBase.Clone()
        $azdoUnsupported.runner = @{
            azDO = @{
                default = @{ pool = @{ vmImage = 'ubuntu-latest' } }
                jobs    = @{ deployment = @{ pool = @{ name = 'Contoso-Linux'; demands = @('Agent.OS -equals Linux') } } }
            }
        }
        $azdoFindings = @(& $evaluate $azdoUnsupported | Where-Object Code -eq 'ALM-118')
        $azdoFindings.Count | Should -Be 2
        @($azdoFindings | Where-Object RunnerStatus -eq 'Unsupported').Count | Should -Be 2
        ($azdoFindings | Where-Object RunnerScope -eq 'build').Message | Should -Match "Azure DevOps build runner uses vmImage 'ubuntu-latest'"
        ($azdoFindings | Where-Object RunnerScope -eq 'deployment').ComponentName | Should -Be 'runner.azDO.jobs.deployment.pool.name'

        $azdoUnknown = $azdoBase.Clone()
        $azdoUnknown.runner = @{ azDO = @{ default = @{ pool = @{ name = 'Contoso-Production' } } } }
        $azdoUnknownFindings = @(& $evaluate $azdoUnknown | Where-Object Code -eq 'ALM-118')
        $azdoUnknownFindings.Count | Should -Be 2
        @($azdoUnknownFindings | Where-Object RunnerStatus -eq 'Unknown').Count | Should -Be 2
        $azdoUnknownFindings[0].Message | Should -Match 'without an Agent.OS demand'

        $disabled = $ubuntu.Clone()
        $disabled.usePackageDeployer = $false
        @(& $evaluate $disabled | Where-Object { $_.Code -in @('ALM-118', 'ALM-119') }).Count | Should -Be 0
    }

    It 'warns about Package Deployer preview limitations and applies suppressions' {
        $root = Join-Path $TestDrive 'package-deployer-limits'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = @{
            provider           = 'GitHub'
            usePackageDeployer = $true
            solutions          = @(@{ name = 'Core'; deployUnmanaged = $true }, @{ name = 'Other' })
            pacCliVersion      = 'prerelease'
            runner             = @{ GitHub = @{ default = @{ runsOn = @('windows-latest'); container = @{ image = 'ghcr.io/example/runner:1.0' } } } }
        }

        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts @{ ApplicationConfiguration = $configuration } | Where-Object Code -eq 'ALM-119')
        $findings.Count | Should -Be 4
        $unmanaged = @($findings | Where-Object ComponentName -eq 'Core')
        $unmanaged.Count | Should -Be 1
        $unmanaged[0].SolutionName | Should -Be 'Core'
        $unmanaged[0].Message | Should -Match 'deployUnmanaged.*fall back'
        $unmanaged[0].DocumentationUrl | Should -Match 'warnings/alm-119-package-deployer-limitation\.md$'
        ($findings | Where-Object ComponentName -eq 'pacCliVersion').Message | Should -Match 'prerelease.*MSI launcher'
        @($findings | Where-Object ComponentKind -eq 'Runner').Count | Should -Be 2
        ($findings | Where-Object { $_.ComponentKind -eq 'Runner' -and $_.RunnerScope -eq 'build' }).Message | Should -Match 'job container.*GitHub-hosted Windows runners do not support job containers'

        $noSolutions = @{
            provider           = 'GitHub'
            usePackageDeployer = $true
            solutions          = @()
        }
        $noSolutionFindings = @(Get-AlmConfigurationDiagnostic -Configuration $noSolutions -RepositoryRoot $root -Facts @{ ApplicationConfiguration = $noSolutions } | Where-Object Code -eq 'ALM-119')
        $noSolutionFindings.Count | Should -Be 1
        $noSolutionFindings[0].ComponentName | Should -Be 'solutions'
        $noSolutionFindings[0].Message | Should -Match 'no solution is configured'

        $suppressed = $configuration.Clone()
        $suppressed.warningSuppressions = @(@{ id = 'ALM-119'; scope = 'global'; reason = 'Reviewed preview limits.' })
        @(Get-AlmConfigurationDiagnostic -Configuration $suppressed -RepositoryRoot $root -Facts @{ ApplicationConfiguration = $suppressed } | Where-Object Code -eq 'ALM-119').Count | Should -Be 0
        @(Get-AlmConfigurationDiagnostic -Configuration $suppressed -RepositoryRoot $root -Facts @{ ApplicationConfiguration = $suppressed } -IncludeSuppressed | Where-Object { $_.Code -eq 'ALM-119' -and $_.Suppressed }).Count | Should -Be 4

        $disabled = $configuration.Clone()
        $disabled.usePackageDeployer = $false
        @(Get-AlmConfigurationDiagnostic -Configuration $disabled -RepositoryRoot $root -Facts @{ ApplicationConfiguration = $disabled } | Where-Object Code -eq 'ALM-119').Count | Should -Be 0
    }
}
