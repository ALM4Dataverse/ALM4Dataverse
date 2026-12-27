BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $script:importTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/import.yml') -Raw
    $script:buildTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/jobs/build.yml') -Raw

    function Get-PipelineScript {
        param([Parameter(Mandatory)][string]$Template, [Parameter(Mandatory)][string]$DisplayName)

        $pattern = '(?ms)^(?<indent> *)- pwsh: \|\r?\n(?<script>(?:(?!^\k<indent>  displayName:).)*?)^\k<indent>  displayName: ''' +
            [regex]::Escape($DisplayName) + ''''
        $match = [regex]::Match($Template, $pattern)
        if (-not $match.Success) { throw "Could not find pipeline step '$DisplayName'." }
        return $match.Groups['script'].Value
    }

    function ConvertTo-TestScript {
        param([string]$Script, [bool]$UseExtension, [string]$BaselineId = '', [bool]$RequiresDataverse = $true)

        $Script = $Script.Replace('${{ parameters.useAlm4DataverseExtension }}', $UseExtension.ToString().ToLowerInvariant())
        $Script = $Script.Replace('${{ parameters.requiresDataverse }}', $RequiresDataverse.ToString().ToLowerInvariant())
        $Script = $Script.Replace('$(ALM4DataverseSetConnectionVariables.EnvironmentUrl)', 'https://example.crm.dynamics.com')
        $Script = $Script.Replace('$(Pipeline.Workspace)', '/workspace')
        $Script = $Script.Replace('$(Build.ArtifactStagingDirectory)', '/candidate')
        $Script = $Script.Replace('$(snapshot.BaselinePath)', '/workspace/build-validation-baseline')
        $Script = $Script.Replace('$(BuildValidationBaselineBuildId)', $BaselineId)
        $Script = $Script.Replace('. "/workspace/alm/pipelines/scripts/environment-values.ps1"', 'function Resolve-AlmEnvironmentValues { param([string]$ConfigRoot, [string]$RepositoryRoot, [string]$EnvironmentName, [switch]$SkipVariables, [switch]$SkipSecrets) $null = @($ConfigRoot, $RepositoryRoot, $EnvironmentName, $SkipVariables, $SkipSecrets) }')
        $Script = $Script.Replace('. "/workspace/alm/pipelines/scripts/common.ps1"', 'Initialize-TestCommon')
        $Script = $Script.Replace('& $validateDeploymentScript', 'Invoke-TestValidate')
        $Script = $Script.Replace('& "/workspace/alm/pipelines/scripts/installdependencies.ps1"', 'Invoke-TestInstall')
        $Script = $Script.Replace('& "/workspace/alm/pipelines/scripts/connect-az.ps1"', 'Invoke-TestAzure')
        $Script = $Script.Replace('& "/workspace/alm/pipelines/scripts/connect.ps1"', 'Invoke-TestDataverse')
        $Script = $Script.Replace('& "/workspace/alm/pipelines/scripts/import.ps1"', 'Invoke-TestImport')
        $Script = $Script.Replace('& "/candidate/alm/pipelines/scripts/deploy.ps1"', 'Invoke-TestDeploy')
        $Script = $Script.Replace('& $baselineDeployScript', 'Invoke-TestDeploy')
        $Script = $Script.Replace('Push-Location $baselineArtifactsPath', 'Enter-TestBaseline')
        $Script = $Script.Replace('Pop-Location', 'Exit-TestBaseline')
        return [scriptblock]::Create($Script)
    }

    function Invoke-TestInstall {
        param([switch]$ForBuild, [switch]$InfrastructureOnly)
        $null = $ForBuild
        $null = $InfrastructureOnly
    }
    function Initialize-TestCommon {}
    function Enter-TestBaseline {}
    function Exit-TestBaseline {}
    function Invoke-TestValidate {
        param($ConfigRoot, $EnvironmentUrl, [switch]$RequireServiceAccount)
        $null = @($ConfigRoot, $EnvironmentUrl, $RequireServiceAccount)
    }
    function Get-AlmConfig {
        param($BaseDirectory, $LogConfig)
        $null = $BaseDirectory
        $null = $LogConfig
    }
    function Invoke-TestAzure {}
    function Invoke-TestDataverse {
        param($Url)
        $null = $Url
    }
    function Invoke-TestImport {
        param($SourceDirectory, $ArtifactStagingDirectory)
        $null = $SourceDirectory
        $null = $ArtifactStagingDirectory
    }
    function Invoke-TestDeploy {
        param($ArtifactsPath, $Operation)
        $null = @($ArtifactsPath, $Operation)
    }
    function Get-AlmCiTimingPath {
        return ''
    }
    function Start-AlmCiTimingPhase {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test stub for the pipeline timing helper; no state changes occur.')]
        param($Name, $Category, $Detail, $Path, $Scope)
        $null = @($Name, $Category, $Detail, $Path, $Scope)
        return $null
    }
    function Stop-AlmCiTimingPhase {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test stub for the pipeline timing helper; no state changes occur.')]
        param($Timer, $Status)
        $null = @($Timer, $Status)
    }
}

Describe 'Azure DevOps infrastructure authentication' {
    BeforeEach {
        $script:savedAuth = @{}
        foreach ($name in @('AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'AZURE_CLIENT_SECRET', 'AZURE_FEDERATED_TOKEN_FILE')) {
            $script:savedAuth[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        $env:AZURE_CLIENT_ID = 'example-client'
        $env:AZURE_TENANT_ID = 'example-tenant'
        $env:AZURE_CLIENT_SECRET = 'example-secret'
        $env:AZURE_FEDERATED_TOKEN_FILE = $null
        $script:activityLog = [System.Collections.Generic.List[string]]::new()
        $script:candidateModules = @(@{ type = 'bicep' })
        $script:candidateFabric = @()
        $script:baselineModules = @()
        $script:baselineFabric = @()
        $script:baselineDefaultModules = @()
        $script:baselineDefaultFabric = @()
        $script:baselineDefaultsExist = $true
        $script:inBaseline = $false
        Mock Initialize-TestCommon {}
        Mock Enter-TestBaseline { $script:inBaseline = $true }
        Mock Exit-TestBaseline { $script:inBaseline = $false }
        Mock Get-AlmConfig { return @{ modules = $script:candidateModules; fabric = @{ workspaces = $script:candidateFabric } } }
        Mock Import-PowerShellDataFile {
            if ($Path -match '[\\/]alm[\\/]alm-config-defaults\.psd1$') {
                return @{ modules = $script:baselineDefaultModules; fabric = @{ workspaces = $script:baselineDefaultFabric } }
            }
            return @{ modules = $script:baselineModules; fabric = @{ workspaces = $script:baselineFabric } }
        }
        Mock Invoke-TestInstall {
            $installEvent = if (-not $InfrastructureOnly) { 'install' }
            elseif ($script:inBaseline) { 'install:infrastructure:baseline' }
            else { 'install:infrastructure:candidate' }
            $script:activityLog.Add($installEvent)
        }
        Mock Invoke-TestAzure {
            $script:activityLog.Add("azure:$env:AZURE_CLIENT_ID/$env:AZURE_TENANT_ID/$env:AZURE_CLIENT_SECRET")
        }
        Mock Invoke-TestDataverse { $script:activityLog.Add('dataverse') }
        Mock Invoke-TestImport { $script:activityLog.Add('import') }
        Mock Invoke-TestDeploy { $script:activityLog.Add("deploy:$ArtifactsPath") }
        Mock Test-Path {
            if ($LiteralPath -eq '/workspace/build-validation-baseline/alm/alm-config-defaults.psd1') {
                return $script:baselineDefaultsExist
            }
            return $true
        }
    }

    AfterEach {
        foreach ($name in $script:savedAuth.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedAuth[$name], 'Process')
        }
    }

    It 'authenticates before IMPORT with the <Provider> connection' -ForEach @(
        @{ Provider = 'extension'; UseExtension = $true }
        @{ Provider = 'standard'; UseExtension = $false }
    ) {
        $step = Get-PipelineScript -Template $script:importTemplate -DisplayName 'Connect and Import Solutions'
        & (ConvertTo-TestScript -Script $step -UseExtension $UseExtension)
        $script:activityLog | Should -Be @('install', 'azure:example-client/example-tenant/example-secret', 'dataverse', 'import')
    }

    It 'authenticates once before the baseline and candidate using the <Provider> connection' -ForEach @(
        @{ Provider = 'extension'; UseExtension = $true }
        @{ Provider = 'standard'; UseExtension = $false }
    ) {
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $UseExtension -BaselineId '123')
        $script:activityLog | Should -Be @(
            'install', 'azure:example-client/example-tenant/example-secret', 'dataverse',
            'deploy:/workspace/build-validation-baseline', 'deploy:/candidate'
        )
        Should -Invoke Invoke-TestDeploy -Times 2 -Exactly -ParameterFilter { $Operation -eq 'BUILD_VALIDATION' }
    }

    It 'deploys the candidate without a baseline after Azure sign-in' {
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $true)
        $script:activityLog | Should -Be @('install', 'azure:example-client/example-tenant/example-secret', 'dataverse', 'deploy:/candidate')
    }

    It 'does not require Azure sign-in for a module-free <Step>' -ForEach @(
        @{ Step = 'Connect and Import Solutions'; Template = 'import' }
        @{ Step = 'Deploy baseline and candidate to BUILD validation environment'; Template = 'build' }
    ) {
        $script:candidateModules = @()
        $text = if ($Template -eq 'import') { $script:importTemplate } else { $script:buildTemplate }
        & (ConvertTo-TestScript -Script (Get-PipelineScript -Template $text -DisplayName $Step) -UseExtension $true -BaselineId '123')
        Should -Invoke Invoke-TestAzure -Times 0 -Exactly
        Should -Invoke Invoke-TestDataverse -Times 1 -Exactly
    }

    It 'installs only infrastructure tools and signs in when only the baseline has modules' -ForEach @(
        @{ Source = 'configuration' }
        @{ Source = 'defaults' }
    ) {
        $script:candidateModules = @()
        if ($Source -eq 'configuration') { $script:baselineModules = @(@{ type = 'bicep' }) }
        else { $script:baselineDefaultModules = @(@{ type = 'terraform' }) }
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123')
        $script:activityLog | Should -Be @(
            'install', 'install:infrastructure:baseline', 'azure:example-client/example-tenant/example-secret', 'dataverse',
            'deploy:/workspace/build-validation-baseline', 'deploy:/candidate'
        )
        Should -Invoke Get-AlmConfig -Times 1 -Exactly -ParameterFilter { $BaseDirectory -eq '/candidate' }
        Should -Invoke Invoke-TestInstall -Times 1 -Exactly -ParameterFilter { $InfrastructureOnly }
        Should -Invoke Enter-TestBaseline -Times 1 -Exactly
        Should -Invoke Exit-TestBaseline -Times 1 -Exactly
    }

    It 'switches CLI locks without reinstalling PowerShell dependencies when both artifacts have modules' {
        $script:baselineModules = @(@{ type = 'terraform' })
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123')
        $script:activityLog | Should -Be @(
            'install', 'install:infrastructure:baseline',
            'azure:example-client/example-tenant/example-secret', 'dataverse',
            'deploy:/workspace/build-validation-baseline', 'install:infrastructure:candidate',
            'azure:example-client/example-tenant/example-secret', 'deploy:/candidate'
        )
    }

    It 'installs the baseline Fabric CLI without Azure sign-in when only the baseline has Fabric workspaces from <Source>' -ForEach @(
        @{ Source = 'configuration' }
        @{ Source = 'defaults' }
    ) {
        $script:candidateModules = @()
        $fabricWorkspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' })
        if ($Source -eq 'configuration') { $script:baselineFabric = $fabricWorkspaces }
        else { $script:baselineDefaultFabric = $fabricWorkspaces }
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123')
        $script:activityLog | Should -Be @(
            'install', 'install:infrastructure:baseline', 'dataverse',
            'deploy:/workspace/build-validation-baseline', 'deploy:/candidate'
        )
        Should -Invoke Invoke-TestInstall -Times 1 -Exactly -ParameterFilter { $InfrastructureOnly }
    }

    It 'restores candidate Fabric CLI lock without Azure sign-in when only Fabric is configured' {
        $script:candidateModules = @()
        $fabricWorkspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' })
        $script:baselineFabric = $fabricWorkspaces
        $script:candidateFabric = $fabricWorkspaces
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123')
        $script:activityLog | Should -Be @(
            'install', 'install:infrastructure:baseline', 'dataverse',
            'deploy:/workspace/build-validation-baseline', 'install:infrastructure:candidate',
            'deploy:/candidate'
        )
        Should -Invoke Invoke-TestAzure -Times 0 -Exactly
    }

    It 'restores candidate modules after a Fabric baseline before signing in and deploying' {
        $script:baselineFabric = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' })
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123')
        $script:activityLog | Should -Be @(
            'install', 'install:infrastructure:baseline',
            'azure:example-client/example-tenant/example-secret', 'dataverse',
            'deploy:/workspace/build-validation-baseline', 'install:infrastructure:candidate',
            'azure:example-client/example-tenant/example-secret', 'deploy:/candidate'
        )
    }

    It 'does not require a defaults file for an older baseline without modules' {
        $script:candidateModules = @()
        $script:baselineDefaultsExist = $false
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123')
        $script:activityLog | Should -Be @('install', 'dataverse', 'deploy:/workspace/build-validation-baseline', 'deploy:/candidate')
        Should -Invoke Import-PowerShellDataFile -Times 0 -Exactly -ParameterFilter { $Path -like '*/alm/alm-config-defaults.psd1' }
    }

    It 'detects baseline modules even when its defaults file is missing' {
        $script:candidateModules = @()
        $script:baselineDefaultsExist = $false
        $script:baselineModules = @(@{ type = 'bicep' })
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123')
        Should -Invoke Invoke-TestInstall -Times 1 -Exactly -ParameterFilter { $InfrastructureOnly }
        Should -Invoke Invoke-TestAzure -Times 1 -Exactly
    }

    It 'stops if infrastructure-only installation fails' {
        $script:candidateModules = @()
        $script:baselineModules = @(@{ type = 'terraform' })
        Mock Invoke-TestInstall {
            if ($InfrastructureOnly) { throw 'Infrastructure tool installation failed' }
        }
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        { & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123') } | Should -Throw '*Infrastructure tool installation failed*'
        Should -Invoke Exit-TestBaseline -Times 1 -Exactly
        Should -Invoke Invoke-TestAzure -Times 0 -Exactly
        Should -Invoke Invoke-TestDeploy -Times 0 -Exactly
    }

    It 'uses variable-group client-secret credentials without a service connection for Dataverse-independent <Step>' -ForEach @(
        @{ Step = 'Connect and Import Solutions'; Template = 'import' }
        @{ Step = 'Deploy baseline and candidate to BUILD validation environment'; Template = 'build' }
    ) {
        $text = if ($Template -eq 'import') { $script:importTemplate } else { $script:buildTemplate }
        $step = Get-PipelineScript -Template $text -DisplayName $Step
        & (ConvertTo-TestScript -Script $step -UseExtension $true -RequiresDataverse $false -BaselineId '123')
        Should -Invoke Invoke-TestAzure -Times 1 -Exactly
        Should -Invoke Invoke-TestDataverse -Times 1 -Exactly
        if ($Template -eq 'import') {
            Should -Invoke Invoke-TestImport -Times 1 -Exactly
        }
        else {
            Should -Invoke Invoke-TestDeploy -Times 2 -Exactly
        }
        $script:activityLog | Should -Contain 'azure:example-client/example-tenant/example-secret'
    }

    It 'passes extension federated credentials through to Azure sign-in for <Step>' -ForEach @(
        @{ Step = 'Connect and Import Solutions'; Template = 'import' }
        @{ Step = 'Deploy baseline and candidate to BUILD validation environment'; Template = 'build' }
    ) {
        $env:AZURE_CLIENT_SECRET = $null
        $env:AZURE_FEDERATED_TOKEN_FILE = '/credentials/token'
        Mock Invoke-TestAzure { $script:activityLog.Add("federated:$env:AZURE_FEDERATED_TOKEN_FILE") }
        $text = if ($Template -eq 'import') { $script:importTemplate } else { $script:buildTemplate }
        & (ConvertTo-TestScript -Script (Get-PipelineScript -Template $text -DisplayName $Step) -UseExtension $true)
        $script:activityLog[1] | Should -Be 'federated:/credentials/token'
    }

    It 'rejects missing standard service principal credentials before <Step>' -ForEach @(
        @{ Step = 'Connect and Import Solutions'; Template = 'import' }
        @{ Step = 'Deploy baseline and candidate to BUILD validation environment'; Template = 'build' }
    ) {
        $env:AZURE_CLIENT_SECRET = $null
        $text = if ($Template -eq 'import') { $script:importTemplate } else { $script:buildTemplate }
        $step = Get-PipelineScript -Template $text -DisplayName $Step
        { & (ConvertTo-TestScript -Script $step -UseExtension $false -BaselineId '123') } | Should -Throw '*credentials could not be resolved*'
        Should -Invoke Invoke-TestAzure -Times 0 -Exactly
        Should -Invoke Invoke-TestImport -Times 0 -Exactly
        Should -Invoke Invoke-TestDeploy -Times 0 -Exactly
    }

    It 'stops <Step> when Azure sign-in fails' -ForEach @(
        @{ Step = 'Connect and Import Solutions'; Template = 'import' }
        @{ Step = 'Deploy baseline and candidate to BUILD validation environment'; Template = 'build' }
    ) {
        Mock Invoke-TestAzure { throw 'Azure sign-in failed' }
        $text = if ($Template -eq 'import') { $script:importTemplate } else { $script:buildTemplate }
        $step = Get-PipelineScript -Template $text -DisplayName $Step
        { & (ConvertTo-TestScript -Script $step -UseExtension $true -BaselineId '123') } | Should -Throw '*Azure sign-in failed*'
        Should -Invoke Invoke-TestDataverse -Times 0 -Exactly
        Should -Invoke Invoke-TestImport -Times 0 -Exactly
        Should -Invoke Invoke-TestDeploy -Times 0 -Exactly
    }

    It 'uses the current helper for both old baseline and candidate artifacts' {
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Deploy baseline and candidate to BUILD validation environment'
        $step | Should -Match ([regex]::Escape('& "$(Pipeline.Workspace)/alm/pipelines/scripts/connect-az.ps1"'))
        $step | Should -Not -Match 'baseline.*connect-az\.ps1'
        $step | Should -Not -Match 'ArtifactStagingDirectory.*connect-az\.ps1'
        $step | Should -Match ([regex]::Escape('& $baselineDeployScript'))
    }

    It 'maps extension credentials and preserves the standard connection and secret mappings in <Template>' -ForEach @(
        @{ Template = 'import'; DisplayName = 'Connect and Import Solutions' }
        @{ Template = 'build'; DisplayName = 'Deploy baseline and candidate to BUILD validation environment' }
    ) {
        $text = if ($Template -eq 'import') { $script:importTemplate } else { $script:buildTemplate }
        $tail = $text.Substring($text.IndexOf("displayName: '$DisplayName'"))
        $tail | Should -Match 'AZURE_CLIENT_ID: \$\(AZURE_CLIENT_ID\)'
        $tail | Should -Match 'AZURE_TENANT_ID: \$\(AZURE_TENANT_ID\)'
        $tail | Should -Match 'AZURE_CLIENT_SECRET: \$\(AZURE_CLIENT_SECRET\)'
        $tail | Should -Match 'AZURE_FEDERATED_TOKEN_FILE: \$\(AZURE_FEDERATED_TOKEN_FILE\)'
        $tail | Should -Match 'AZURE_CLIENT_ID: \$\(PowerPlatformSetConnectionVariables\.BuildTools\.ApplicationId\)'
        $tail | Should -Match 'AZURE_TENANT_ID: \$\(PowerPlatformSetConnectionVariables\.BuildTools\.TenantId\)'
        $tail | Should -Match 'AZURE_CLIENT_SECRET: \$\(PowerPlatformSetConnectionVariables\.BuildTools\.ClientSecret\)'
        $tail | Should -Match '\$\{\{ each secretVariable in parameters\.secretVariables \}\}'
        $tail | Should -Match "if or\(ne\(parameters\.requiresDataverse, true\), ne\(secretVariable, 'AZURE_CLIENT_SECRET'\)\)"
    }

    It 'keeps Azure sign-in in the conditional validation deployment, not pack-only BUILD' {
        $script:buildTemplate | Should -Match "(?s)displayName: 'Deploy baseline and candidate to BUILD validation environment'\s+condition: and\(succeeded\(\), eq\(variables\['snapshot.Ready'\], 'true'\), ne\(variables\['BuildValidationEnvironmentName'\], ''\)\)"
        $packStep = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Install Dependencies and Build artifacts'
        $packStep | Should -Not -Match 'connect-az\.ps1'
    }
}

Describe 'Azure DevOps conditional Az connection' {
    BeforeAll {
        $script:deployStageTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/deploy-environment.yml') -Raw
        $script:analyzeStageTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/analyze-environment.yml') -Raw

        function ConvertTo-DeployStageTestScript {
            param([bool]$RequiresDataverse = $true)
            $Script = Get-PipelineScript -Template $script:deployStageTemplate -DisplayName 'Connect and Run Deployment Script from Artifacts'
            $Script = $Script.Replace('${{ parameters.requiresDataverse }}', $RequiresDataverse.ToString().ToLowerInvariant())
            $Script = $Script.Replace('${{ parameters.useAlm4DataverseExtension }}', 'true')
            $Script = $Script.Replace('$(ALM4DataverseSetConnectionVariables.EnvironmentUrl)', 'https://example.crm.dynamics.com')
            $Script = $Script.Replace('$(Pipeline.Workspace)', '/workspace')
            $Script = $Script.Replace('$(Build.ArtifactStagingDirectory)', '/candidate')
            $Script = $Script.Replace('. "$artifactRoot/alm/pipelines/scripts/environment-values.ps1"', 'function Resolve-AlmEnvironmentValues { param([string]$ConfigRoot, [string]$RepositoryRoot, [string]$EnvironmentName) $null = @($ConfigRoot, $RepositoryRoot, $EnvironmentName) }')
            $Script = $Script.Replace('. "$artifactRoot/alm/pipelines/scripts/common.ps1"', '')
            $Script = $Script.Replace('& "/workspace/build/artifacts/alm/pipelines/scripts/installdependencies.ps1" -ForPlaywrightTests', 'Invoke-StageTestInstall')
            $Script = $Script.Replace('& $validateDeploymentScript', 'Invoke-StageTestValidate')
            $Script = $Script.Replace('& $connectAzScript', 'Invoke-StageTestAzure')
            $Script = $Script.Replace('& "$artifactRoot/alm/pipelines/scripts/connect.ps1" -Url $environmentUrl', 'Invoke-StageTestDataverse')
            $Script = $Script.Replace('& "/workspace/build/artifacts/alm/pipelines/scripts/deploy.ps1"', 'Invoke-StageTestDeploy')
            return [scriptblock]::Create($Script)
        }

        function ConvertTo-AnalyzeStageTestScript {
            param([bool]$RequiresDataverse = $true)
            $Script = Get-PipelineScript -Template $script:analyzeStageTemplate -DisplayName 'Connect and analyze without deployment'
            $Script = $Script.Replace('${{ parameters.requiresDataverse }}', $RequiresDataverse.ToString().ToLowerInvariant())
            $Script = $Script.Replace('${{ parameters.useAlm4DataverseExtension }}', 'true')
            $Script = $Script.Replace('${{ parameters.environmentName }}', 'TEST')
            $Script = $Script.Replace('$(AnalysisCandidatePath)', '/candidate')
            $Script = $Script.Replace('$(AnalysisBaselinePath)', '/baseline')
            $Script = $Script.Replace('$(ALM4DataverseSetConnectionVariables.EnvironmentUrl)', 'https://example.crm.dynamics.com')
            $Script = $Script.Replace('$(AnalysisBaselineBuildId)', '')
            $Script = $Script.Replace('$(AnalysisCandidateBuildId)', '')
            $Script = $Script.Replace('$(AnalysisBaselineState)', '')
            $Script = $Script.Replace('$(Pipeline.Workspace)', '/workspace')
            $Script = $Script.Replace('. (Join-Path $scriptRoot ''environment-values.ps1'')', 'function Resolve-AlmEnvironmentValues { param([string]$ConfigRoot, [string]$RepositoryRoot, [string]$EnvironmentName) $null = @($ConfigRoot, $RepositoryRoot, $EnvironmentName) }')
            $Script = $Script.Replace('. (Join-Path $scriptRoot ''common.ps1'')', '')
            $Script = $Script.Replace('& (Join-Path $scriptRoot ''installdependencies.ps1'')', 'Invoke-StageTestInstall -ForPlaywrightTests')
            $Script = $Script.Replace('& $validateDeploymentScript', 'Invoke-StageTestValidate')
            $Script = $Script.Replace('& $connectAzScript', 'Invoke-StageTestAzure')
            $Script = $Script.Replace('& (Join-Path $scriptRoot ''connect.ps1'') -Url $environmentUrl', 'Invoke-StageTestDataverse')
            $Script = $Script.Replace('& $analyzerScript', 'Invoke-TestAnalyze')
            return [scriptblock]::Create($Script)
        }

        function Invoke-StageTestInstall { param([switch]$ForPlaywrightTests) $null = $ForPlaywrightTests; $script:activityLog.Add('install') }
        function Invoke-StageTestValidate {
            param($ConfigRoot, $EnvironmentUrl, [switch]$RequireServiceAccount)
            $null = @($EnvironmentUrl, $RequireServiceAccount)
            $script:activityLog.Add("validate:$ConfigRoot")
        }
        function Invoke-StageTestAzure { $script:activityLog.Add("azure:$env:AZURE_CLIENT_ID/$env:AZURE_TENANT_ID/$env:AZURE_CLIENT_SECRET") }
        function Invoke-StageTestDataverse { param($Url) $null = $Url; $script:activityLog.Add('dataverse') }
        function Invoke-StageTestDeploy { param($ArtifactsPath, $Operation) $script:activityLog.Add("deploy:$ArtifactsPath"); $null = $Operation }
        function Invoke-TestAnalyze {
            param($BaselineArtifactsPath, $CandidateArtifactsPath, $EnvironmentName, $BaselineBuildId, $CandidateBuildId, $BaselineState, $ReportPath)
            $null = @($BaselineArtifactsPath, $CandidateArtifactsPath, $EnvironmentName, $BaselineBuildId, $CandidateBuildId, $BaselineState)
            $script:activityLog.Add('analyze')
            Set-Content -LiteralPath $ReportPath -Value '{}'
            Set-Content -LiteralPath ([System.IO.Path]::ChangeExtension($ReportPath, '.md')) -Value '# report'
        }
    }

    BeforeEach {
        $script:savedDeploymentAuth = @{}
        foreach ($name in @('AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'AZURE_CLIENT_SECRET', 'AZURE_FEDERATED_TOKEN_FILE', 'BUILD_ARTIFACTSTAGINGDIRECTORY')) {
            $script:savedDeploymentAuth[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $env:AZURE_CLIENT_ID = 'example-client'
        $env:AZURE_TENANT_ID = 'example-tenant'
        $env:AZURE_CLIENT_SECRET = 'example-secret'
        $env:AZURE_FEDERATED_TOKEN_FILE = $null
        $stagingDirectory = Join-Path $TestDrive ("analysis-staging-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $stagingDirectory -Force | Out-Null
        $env:BUILD_ARTIFACTSTAGINGDIRECTORY = $stagingDirectory
        $script:activityLog = [System.Collections.Generic.List[string]]::new()
        $script:stageConfigModules = @()
        Mock Test-Path { return $true }
        Mock Get-AlmConfig {
            param($BaseDirectory, $LogConfig)
            $null = @($BaseDirectory, $LogConfig)
            return @{ modules = $script:stageConfigModules }
        }
    }

    AfterEach {
        foreach ($name in $script:savedDeploymentAuth.Keys) {
            $savedValue = $script:savedDeploymentAuth[$name]
            if ([string]::IsNullOrEmpty($savedValue)) {
                Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
            }
            else {
                [Environment]::SetEnvironmentVariable($name, $savedValue)
            }
        }
    }

    It 'skips Azure sign-in for a Dataverse-independent deploy without modules' {
        & (ConvertTo-DeployStageTestScript -RequiresDataverse $false)

        $script:activityLog | Should -Be @(
            'install',
            'validate:/workspace/build/artifacts',
            'dataverse',
            'deploy:/workspace/build/artifacts'
        )
        Should -Invoke Get-AlmConfig -Times 1 -Exactly -ParameterFilter { $BaseDirectory -eq '/workspace/build/artifacts' }
    }

    It 'signs in before deployment when a Dataverse-independent deploy configures infrastructure modules' {
        $script:stageConfigModules = @(@{ type = 'bicep' })

        & (ConvertTo-DeployStageTestScript -RequiresDataverse $false)

        $script:activityLog | Should -Be @(
            'install',
            'validate:/workspace/build/artifacts',
            'azure:example-client/example-tenant/example-secret',
            'dataverse',
            'deploy:/workspace/build/artifacts'
        )
    }

    It 'always signs in before a Dataverse-dependent deploy without loading configuration twice' {
        & (ConvertTo-DeployStageTestScript -RequiresDataverse $true)

        $script:activityLog | Should -Be @(
            'install',
            'validate:/workspace/build/artifacts',
            'azure:example-client/example-tenant/example-secret',
            'dataverse',
            'deploy:/workspace/build/artifacts'
        )
        Should -Invoke Get-AlmConfig -Times 0 -Exactly
    }

    It 'skips Azure sign-in for Dataverse-independent analysis without modules' {
        & (ConvertTo-AnalyzeStageTestScript -RequiresDataverse $false)

        $script:activityLog | Should -Be @(
            'install',
            'validate:/candidate',
            'dataverse',
            'analyze'
        )
        Should -Invoke Get-AlmConfig -Times 1 -Exactly -ParameterFilter { $BaseDirectory -eq '/candidate' }
    }

    It 'signs in before Dataverse-independent analysis that plans infrastructure modules' {
        $script:stageConfigModules = @(@{ type = 'terraform' })

        & (ConvertTo-AnalyzeStageTestScript -RequiresDataverse $false)

        $script:activityLog | Should -Be @(
            'install',
            'validate:/candidate',
            'azure:example-client/example-tenant/example-secret',
            'dataverse',
            'analyze'
        )
    }

    It 'always signs in before Dataverse-dependent analysis' {
        & (ConvertTo-AnalyzeStageTestScript -RequiresDataverse $true)

        $script:activityLog | Should -Be @(
            'install',
            'validate:/candidate',
            'azure:example-client/example-tenant/example-secret',
            'dataverse',
            'analyze'
        )
        Should -Invoke Get-AlmConfig -Times 0 -Exactly
    }
}

Describe 'Azure DevOps BUILD version branch resolution' {
    BeforeAll {
        $script:buildResolutionRepoRoot = Split-Path $PSScriptRoot -Parent
        $script:prBuildConfigRoot = Join-Path $TestDrive 'pr-build-config'
        New-Item -ItemType Directory -Path $script:prBuildConfigRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:prBuildConfigRoot 'alm-config.psd1') -Value "@{ buildVersion = @{ default = '1.0'; branches = @{ main = '2.5' } } }"
        $script:savedTargetBranch = $env:ALM_BUILD_TARGET_BRANCH
    }

    AfterEach {
        $env:ALM_BUILD_TARGET_BRANCH = $script:savedTargetBranch
    }

    It 'resolves the version step for a pull-request merge ref from its target branch' {
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Resolve BUILD SemVer and set run name'
        $scriptText = $step.
            Replace('. "$(Pipeline.Workspace)/alm/pipelines/scripts/common.ps1"', ". '$($script:buildResolutionRepoRoot)/pipelines/scripts/common.ps1'").
            Replace('"$(Pipeline.Workspace)/self"', "'$($script:prBuildConfigRoot)'").
            Replace('"$(Build.SourceBranch)"', "'refs/pull/42/merge'").
            Replace('"$(Build.BuildId)"', "'42'").
            Replace('$(Build.Repository.Name)', 'Example')

        $env:ALM_BUILD_TARGET_BRANCH = 'main'
        $output = & ([scriptblock]::Create($scriptText)) 6>&1 | Out-String

        $output | Should -Match '##vso\[build\.updatebuildnumber\]Example-2\.5\.42-main'
        $output | Should -Match 'Resolved BUILD version 2\.5\.42-main'
    }

    It 'keeps a branch push on its own version line' {
        $step = Get-PipelineScript -Template $script:buildTemplate -DisplayName 'Resolve BUILD SemVer and set run name'
        $scriptText = $step.
            Replace('. "$(Pipeline.Workspace)/alm/pipelines/scripts/common.ps1"', ". '$($script:buildResolutionRepoRoot)/pipelines/scripts/common.ps1'").
            Replace('"$(Pipeline.Workspace)/self"', "'$($script:prBuildConfigRoot)'").
            Replace('"$(Build.SourceBranch)"', "'refs/heads/develop'").
            Replace('"$(Build.BuildId)"', "'43'").
            Replace('$(Build.Repository.Name)', 'Example')

        # Azure DevOps leaves an undefined variable as literal macro text.
        $env:ALM_BUILD_TARGET_BRANCH = '$(System.PullRequest.TargetBranch)'
        $output = & ([scriptblock]::Create($scriptText)) 6>&1 | Out-String

        $output | Should -Match 'Resolved BUILD version 1\.0\.43-develop'
    }
}
